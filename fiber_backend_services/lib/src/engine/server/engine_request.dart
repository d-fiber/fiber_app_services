// Copyright (C) 2026 Fiber
//
// All rights reserved. This script, including its code and logic, is the
// exclusive property of Fiber. Redistribution, reproduction,
// or modification of any part of this script is strictly prohibited
// without prior written permission from Fiber.
//
// Conditions of use:
// - The code may not be copied, duplicated, or used, in whole or in part,
//   for any purpose without explicit authorization.
// - Redistribution of this code, with or without modification, is not
//   permitted unless expressly agreed upon by Fiber.
// - The name "Fiber" and any associated branding, logos, or
//   trademarks may not be used to endorse or promote derived products
//   or services without prior written approval.
//
// Disclaimer:
// THIS SCRIPT AND ITS CODE ARE PROVIDED "AS IS" WITHOUT WARRANTY OF ANY KIND,
// EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE, OR NON-INFRINGEMENT. IN NO EVENT SHALL
// Fiber BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL,
// EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING BUT NOT LIMITED TO LOSS OF USE,
// DATA, PROFITS, OR BUSINESS INTERRUPTION) ARISING OUT OF OR RELATED TO THE USE
// OR INABILITY TO USE THIS SCRIPT, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
//
// Unauthorized copying or reproduction of this script, in whole or in part,
// is a violation of applicable intellectual property laws and will result
// in legal action.

part of '../server.dart';

/// One request routed to Dart, and the way to answer it.
///
/// It is answered once: [respond] with a body held whole,
/// [respondStream] with a body written as it goes, [respondFile] with a
/// file the engine sends, or, when [RequestHead.isWebSocketOpened] says so,
/// [acceptWebSocket]. A request left unanswered past the deadline of its
/// route has already been answered 503 by the engine.
///
/// ```dart
/// void handle(EngineRequest request) async {
///   final body = await request.readBody();
///   request.respond(201, headers: [('location', '/todos/7')], body: body);
/// }
/// ```
final class EngineRequest {
  /// The worker this request reached.
  final EngineWorker _worker;

  /// The number the engine gave this request.
  final int _id;

  /// What the request asks.
  final RequestHead head;

  /// The body that came with the request, when the engine read it whole.
  Uint8List? _inline;

  /// The chunks of a body being read, while it is.
  StreamController<Uint8List>? _body;

  /// Whether a chunk was asked of the engine and has not arrived yet; the
  /// engine refuses a second read while one is in flight.
  var _isReading = false;

  /// Whether [body] or [readBody] was called, after which the body is no
  /// longer here to read.
  var _isBodyTaken = false;

  /// The wait for room in a full streamed response.
  Completer<void>? _writable;

  /// The messages of an accepted socket.
  EngineSocket? _socket;

  /// The body of a streamed answer, while it is open.
  EngineBodySink? _sink;

  /// Whether this request was answered, or its socket accepted.
  var _isAnswered = false;

  EngineRequest._({required this._worker, required this._id, required this.head, required this._inline});

  /// Whether this request was answered, by one of the `respond` calls, or
  /// by [acceptWebSocket], after which every other answer is refused.
  ///
  /// Code that hands a request to handlers it does not control, and
  /// learns from one of them that the request answered itself, checks it
  /// before trusting that word.
  ///
  /// ```dart
  /// if (!request.answered) request.respond(500);
  /// ```
  bool get isAnswered => _isAnswered;

  /// The body as it arrives, chunk by chunk.
  ///
  /// A small body came with the request and arrives in one chunk without
  /// waiting; a larger one is asked of the engine a chunk at a time, each
  /// only once the previous was taken, so a slow reader slows the client
  /// rather than piling the body up. The stream fails with an
  /// [EngineBodyError] when the body grows past the bound of the route or
  /// does not arrive in time, and with an [EngineClosedError] when the
  /// engine no longer holds it: the request was answered before its body
  /// was read, or the server stopped.
  ///
  /// Throws a [StateError] when the body was asked before, by this or by
  /// [readBody]: a second reader would take chunks the first one waits
  /// for, or find nothing left of a body that came with the request.
  Stream<Uint8List> body() {
    if (_isBodyTaken) throw StateError('the body of a request is read once');
    _isBodyTaken = true;
    if (!head.isBodyStreamed) {
      final inline = _inline;
      _inline = null;
      return inline == null ? const Stream.empty() : Stream.value(inline);
    }
    final controller = StreamController<Uint8List>(
      onListen: _readNext,
      onResume: _readNext,
    );
    _body = controller;
    return controller.stream;
  }

  /// Bounds the body, before it is read, to [maxBytes] and to [timeout]
  /// from now, within the bounds of the engine route.
  ///
  /// Code that learns the bound of a request only once it routed it
  /// itself, an endpoint under the fallback, sets it here: the engine then
  /// counts the bytes and keeps the time, and [body] fails with an
  /// [EngineBodyError] past either, so the reader does not count again.
  /// The tighter of the two bounds stands, and the earlier deadline. A
  /// length the client declared over [maxBytes], or a body that came with
  /// the request and is longer, is [BodyBound.tooLarge] at once. A body
  /// that came with the request is whole already, so only its length
  /// counts; a request without a body is [BodyBound.kept].
  ///
  /// ```dart
  /// switch (request.bound(maxBytes: 1 << 20, timeout: const Duration(seconds: 30))) {
  ///   case BodyBound.tooLarge:
  ///     request.respond(413);
  ///   case _:
  ///     final body = await request.readBody();
  /// }
  /// ```
  BodyBound bound({required int maxBytes, required Duration timeout}) {
    final max = maxBytes < 0 ? 0 : maxBytes;
    if (!head.isBodyStreamed) {
      if (_isBodyTaken) return BodyBound.unknown;
      return (_inline?.length ?? 0) > max ? BodyBound.tooLarge : BodyBound.kept;
    }
    if (_isBodyTaken || _worker._isClosed) return BodyBound.unknown;
    final micros = timeout.inMicroseconds;
    return BodyBound.of(engineBoundBody(_worker._server, _id, max, micros < 0 ? 0 : micros));
  }

  /// The whole body, read within the bounds of the route, once, failing
  /// as [body] does.
  Future<Uint8List> readBody() async {
    final builder = BytesBuilder(copy: false);
    await body().forEach(builder.add);
    return builder.takeBytes();
  }

  /// Asks the engine for the next chunk of the body, unless one is already
  /// asked, failing the body when the engine no longer holds it or the
  /// worker closed.
  void _readNext() {
    if (_isReading) return;
    final read = _worker._isClosed ? EngineStatus.unknown : EngineStatus.of(engineReadBody(_worker._server, _id));
    if (read == EngineStatus.ok) {
      _isReading = true;
      return;
    }
    _body
      ?..addError(const EngineClosedError._())
      ..close();
    _body = null;
  }

  /// Handles the event of [kind] with [bytes], which the engine frees
  /// once this returns.
  void _receive({required int kind, required Uint8List bytes}) {
    switch (kind) {
      case _Event.bodyChunk:
        _isReading = false;
        final controller = _body;
        if (controller == null) return;
        controller.add(Uint8List.fromList(bytes));
        if (!controller.isPaused) _readNext();
      case _Event.bodyEnd:
        _isReading = false;
        _body?.close();
        _body = null;
      case _Event.bodyError:
        _isReading = false;
        final reason = BodyErrorReason.of(bytes.isEmpty ? 0 : bytes[0]);
        _body?.addError(EngineBodyError._(reason));
        _body?.close();
        _body = null;
      case _Event.writable:
        _writable?.complete();
        _writable = null;
      case _Event.socketText:
        _socket?._add(message: utf8.decode(bytes), size: bytes.length);
      case _Event.socketBinary:
        _socket?._add(message: Uint8List.fromList(bytes), size: bytes.length);
      case _Event.socketClosed:
        _socket?._closed(readClosed(bytes));
        _forget();
    }
  }

  /// Drops this request from its worker, once nothing more comes for it;
  /// its streamed body, if any, is over.
  void _forget() {
    _sink = null;
    _worker._requests.remove(_id);
  }

  /// Settles what still waits on this request once its worker closed, as
  /// [EngineWorker.close] says.
  void _abandon() {
    _body
      ?..addError(const EngineClosedError._())
      ..close();
    _body = null;
    _writable?.completeError(const EngineClosedError._());
    _writable = null;
    _socket?._closed(const Close(code: 1001, reason: 'the server stopped'));
  }

  /// Answers 500 when the route failed before it answered, or breaks its
  /// streamed body when it failed while the body was still open, so the
  /// client sees the answer cut short at once rather than wait for the
  /// rest forever.
  void _fail() {
    if (!_isAnswered) {
      respond(500);
    } else {
      _sink?.abort();
    }
  }

  /// Answers with [status], [headers] and [body], held whole.
  ///
  /// A [status] outside 200 to 599, which a route does not send, or a
  /// header the engine cannot send, turns the answer into a 500, logged by
  /// the engine with the status or the name of the header.
  ///
  /// Returns [EngineStatus.late] when the engine already answered 503, and
  /// [EngineStatus.unknown] when the request was answered before or its
  /// worker closed, the server stopped among them.
  EngineStatus respond(
    int status, {
    List<HeaderField> headers = const [],
    List<int>? body,
  }) {
    final bytes = body == null
        ? Uint8List(0)
        : body is Uint8List
        ? body
        : Uint8List.fromList(body);
    return _answer(status: status, headers: headers, body: bytes, kind: 0);
  }

  /// Answers with [status] and [headers], and a body written through the
  /// sink this returns, or null when the request was answered before.
  EngineBodySink? respondStream(
    int status, {
    List<HeaderField> headers = const [],
  }) {
    final answered = _answer(status: status, headers: headers, body: Uint8List(0), kind: 1, isKept: true);
    if (answered != EngineStatus.ok) return null;
    return _sink = EngineBodySink._(this);
  }

  /// Answers with [status], [headers] and the file at [path], which the
  /// engine reads as it sends it, with its length; a file that cannot be
  /// read is answered 500.
  ///
  /// The engine opens [path] as it is given, with the rights of the
  /// process and no root it must stay under: a route that builds [path]
  /// from the request, a parameter or a query, resolves it against its own
  /// directory and refuses `..` and absolute paths first, or it serves any
  /// file the process can read.
  ///
  /// ```dart
  /// request.respondFile(200, '/srv/reports/${report.id}.pdf');
  /// ```
  EngineStatus respondFile(
    int status,
    String path, {
    List<HeaderField> headers = const [],
  }) => _answer(status: status, headers: headers, body: utf8.encode(path), kind: 2);

  /// Sends the answer of [kind] to the engine, forgetting the request
  /// unless [isKept] says its body is still to be written.
  ///
  /// A [status] outside 0 to 65 535 reaches the engine as the nearest of
  /// the two, refused as any status outside 200 to 599, rather than cut to
  /// 16 bits into one it would send.
  ///
  /// A request answered before, or a closed worker, answers
  /// [EngineStatus.unknown] without calling the engine: the engine would
  /// refuse a second answer too, but this request would be forgotten
  /// along the way, and the events of the answer it already gave, room in
  /// a streamed body or messages of a socket, would reach nobody.
  EngineStatus _answer({
    required int status,
    required List<HeaderField> headers,
    required Uint8List body,
    required int kind,
    bool isKept = false,
  }) {
    if (_isAnswered || _worker._isClosed) return EngineStatus.unknown;
    final encoded = writeHeaders(headers);
    _isAnswered = true;
    final answered = EngineStatus.of(
      engineRespond(
        _worker._server,
        _id,
        status.clamp(0, 0xFFFF),
        encoded.address,
        encoded.length,
        body.address,
        body.length,
        kind,
      ),
    );
    if (!isKept || answered != EngineStatus.ok) _forget();
    return answered;
  }

  /// Accepts the WebSocket this request opens, naming [protocol] among
  /// those the client offered, or the route's choice when it is null,
  /// with [headers] on the `101`.
  ///
  /// [pingInterval] and [maxMessageBytes], when given, replace the bounds
  /// of the route, and [maxQueuedBytes] bounds the bytes of the messages
  /// that wait in the engine for a client that reads slower than the
  /// route sends: past it, [EngineSocket.send] returns
  /// [EngineStatus.full], as it does past 1024 messages sent and not
  /// taken. A route that
  /// is not a WebSocket route, or the fallback, has no bounds of its own,
  /// so the engine's defaults apply unless given here; the engine let such
  /// an opening through without checking its `Origin`, which the code that
  /// accepts it checks first ([RequestHead.isWebSocketOpened]).
  ///
  /// Returns null when the request does not open a WebSocket, or its
  /// worker closed, and the request is then still to be answered; null
  /// too when it was answered before, the socket already accepted among
  /// them, which stays as it was. Throws an [ArgumentError] for a bound
  /// that is zero or less.
  ///
  /// ```dart
  /// final socket = request.acceptWebSocket(
  ///   protocol: 'scribe',
  ///   pingInterval: const Duration(seconds: 30),
  ///   maxQueuedBytes: 1 << 20,
  /// );
  /// ```
  EngineSocket? acceptWebSocket({
    String? protocol,
    List<HeaderField> headers = const [],
    Duration? pingInterval,
    int? maxMessageBytes,
    int? maxQueuedBytes,
  }) {
    final pingMs = _positive(value: pingInterval?.inMilliseconds, name: 'pingInterval');
    final maxMessage = _positive(value: maxMessageBytes, name: 'maxMessageBytes');
    final maxQueued = _positive(value: maxQueuedBytes, name: 'maxQueuedBytes');
    if (!head.isWebSocketOpened || _isAnswered || _worker._isClosed) return null;
    final encoded = writeHeaders(headers);
    final name = protocol == null ? Uint8List(0) : utf8.encode(protocol);
    final socket = EngineSocket._(this);
    _socket = socket;
    final accepted = EngineStatus.of(
      engineAcceptSocket(
        _worker._server,
        _id,
        name.address,
        protocol == null ? -1 : name.length,
        encoded.address,
        encoded.length,
        pingMs,
        maxMessage,
        maxQueued,
      ),
    );
    if (accepted != EngineStatus.ok) {
      _socket = null;
      return null;
    }
    _isAnswered = true;
    return socket;
  }

  /// [value] as the engine reads a bound, zero for none, when it is null.
  ///
  /// Throws an [ArgumentError] naming [name] for a value of zero or less,
  /// which the engine would take for no bound.
  static int _positive({required int? value, required String name}) {
    if (value == null) return 0;
    if (value < 1) throw ArgumentError.value(value, name, 'must be positive');
    return value;
  }
}
