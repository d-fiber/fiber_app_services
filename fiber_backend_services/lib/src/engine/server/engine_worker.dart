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

/// The place of an isolate among the workers of a server, which receives
/// a share of its requests.
///
/// The engine hands its requests to its workers in turn, so a server
/// started on one isolate and attached to by others answers from as many
/// cores as it has isolates. A worker keeps its isolate alive until it is
/// closed.
///
/// ```dart
/// // in another isolate, given the address of the server
/// final worker = EngineWorker.attach(address, handle);
/// // ... when the isolate stops
/// worker.close();
/// ```
final class EngineWorker {
  /// The server.
  final Pointer<Void> _server;

  /// What answers each request.
  final FutureOr<void> Function(EngineRequest request) _onRequest;

  /// Where the failures of the routes and of the events go.
  final void Function(Object error, StackTrace stackTrace) _onError;

  /// The port the engine wakes this worker through.
  late final RawReceivePort _port;

  /// The number the engine gave this worker.
  late final int _number;

  /// The requests not finished with, by number.
  final Map<int, EngineRequest> _requests = {};

  /// Whether this worker was closed, after which the server it points to
  /// may be freed, so no call on it reaches the engine.
  var _isClosed = false;

  EngineWorker._({required this._server, required this._onRequest, required this._onError});

  /// Attaches the current isolate to the server at [address], serving its
  /// share of the requests to [onRequest], and handing what a route throws
  /// to [onError], the standard error by default.
  ///
  /// The engine calls this isolate back outside any zone the host set up,
  /// so a failure left to the zone would end the isolate; [onError] is
  /// where the host logs it instead.
  factory EngineWorker.attach({
    required int address,
    required FutureOr<void> Function(EngineRequest request) onRequest,
    void Function(Object error, StackTrace stackTrace) onError = _writeError,
  }) => EngineWorker._attached(address: address, onRequest: onRequest, onError: onError);

  /// The worker of [onRequest] on the server at [address], attached, its
  /// failures handed to [onError], which [EngineServer.start] builds as
  /// well.
  factory EngineWorker._attached({
    required int address,
    required FutureOr<void> Function(EngineRequest request) onRequest,
    required void Function(Object error, StackTrace stackTrace) onError,
  }) {
    final worker = EngineWorker._(
      server: Pointer<Void>.fromAddress(address),
      onRequest: onRequest,
      onError: onError,
    );
    final port = engineReceivePort(onPost: worker._receive, name: 'engine worker');
    worker
      .._port = port
      .._number = engineWorkerAttach(worker._server, enginePort(port));
    return worker;
  }

  /// What the engine counted so far, in the text format of Prometheus, as
  /// [EngineServer.metrics] gives it, read through the reference this
  /// worker holds to the server.
  ///
  /// Throws a [StateError] once [close] was called, since the server may
  /// be freed by then.
  String metrics() {
    if (_isClosed) throw StateError('the worker is closed');
    final length = calloc<IntPtr>();
    try {
      final data = engineServerMetrics(_server, length);
      final text = utf8.decode(data.asTypedList(length.value));
      engineFree(data, length.value);
      return text;
    } finally {
      calloc.free(length);
    }
  }

  /// Detaches this worker: its requests in flight are answered 500 by the
  /// engine, and its isolate is no longer kept alive.
  ///
  /// What still waits on a request of this worker settles at once, since
  /// no event will come for it any more: a body read and a write waiting
  /// for room fail with an [EngineClosedError], and the messages of a
  /// socket end with a close of 1001, the code of a server going away.
  ///
  /// Every call on a request of this worker afterwards is refused without
  /// reaching the engine, since the reference this worker held may have
  /// been the last one to the server. A second call does nothing.
  void close() {
    if (_isClosed) return;
    _isClosed = true;
    engineWorkerDetach(_server, _number);
    _port.close();
    for (final request in _requests.values.toList()) {
      request._abandon();
    }
    _requests.clear();
  }

  /// Runs the route on [request], answering 500 when it fails before it
  /// answered, or cutting its streamed body short when it fails while
  /// writing it, so that the client is not left waiting.
  ///
  /// The failure itself goes to the `onError` of this worker.
  void _serve(EngineRequest request) {
    void failed(Object error, StackTrace stackTrace) {
      request._fail();
      _report(onError: _onError, error: error, stackTrace: stackTrace);
    }

    try {
      final served = _onRequest(request);
      if (served is Future<void>) served.catchError(failed);
    } on Object catch (error, stackTrace) {
      failed(error, stackTrace);
    }
  }

  /// Takes the events waiting for this worker when [kind], posted by the
  /// engine, says some wait.
  void _receive(Object? kind) {
    if (kind == _Event.wake && !_isClosed) _drain(server: _server, worker: _number, handle: _handle, onError: _onError);
  }

  /// Handles the event of [kind] about the request [id], with [bytes],
  /// which are freed once this returns.
  ///
  /// A request whose bytes do not decode is answered 500 at once, then its
  /// [FormatException] rethrown for `onError`, since no route can answer
  /// it and the client would otherwise wait for the deadline.
  void _handle(int kind, int id, Uint8List bytes) {
    if (kind == _Event.request) {
      final DecodedRequest decoded;
      try {
        decoded = readRequest(bytes);
      } on FormatException {
        final none = writeHeaders(const []);
        engineRespond(
          _server,
          id,
          500,
          none.address,
          none.length,
          nullptr,
          0,
          0,
        );
        rethrow;
      }
      final request = EngineRequest._(worker: this, id: id, head: decoded.head, inline: decoded.body);
      _requests[id] = request;
      _serve(request);
    } else {
      _requests[id]?._receive(kind: kind, bytes: bytes);
    }
  }
}
