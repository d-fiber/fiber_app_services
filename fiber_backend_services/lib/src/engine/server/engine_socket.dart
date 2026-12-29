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

/// Whether [code] is one a close frame may carry: 1000 to 4999, except the
/// four that RFC 6455 reserves for what an endpoint reports.
///
/// ```dart
/// _isSendableCloseCode(4000); // true
/// _isSendableCloseCode(1005); // false, no code was received
/// ```
bool _isSendableCloseCode(int code) =>
    code >= 1000 && code <= 4999 && code != 1004 && code != 1005 && code != 1006 && code != 1015;

/// A WebSocket the route accepted.
///
/// Its [messages] are a [String] for a text message and a [Uint8List] for
/// a binary one, each at most the bound of the route; [done] completes
/// with the code and the reason of the close, whoever closed. Sending
/// never waits: past the messages the client has not taken, [send]
/// returns [EngineStatus.full], and the route drops the message or closes.
///
/// Messages the route has not read yet, while [messages] has no listener
/// or is paused, wait here, up to [maxUnreadMessages] messages or
/// [maxUnreadBytes] bytes; past either, the socket closes with 1008, so a
/// client that sends faster than the route reads cannot fill the memory of
/// the server.
///
/// ```dart
/// final socket = request.acceptWebSocket();
/// socket?.messages.listen((message) => socket.send(message));
/// ```
final class EngineSocket {
  /// The most messages that wait unread before the socket closes.
  static const maxUnreadMessages = 1024;

  /// The most bytes of messages that wait unread before the socket
  /// closes, one mebibyte.
  static const maxUnreadBytes = 1 << 20;

  /// The request that opened this socket.
  final EngineRequest _request;

  /// The messages, as the route reads them.
  late final StreamController<Object> _messages = StreamController(
    onListen: _deliver,
    onResume: _deliver,
  );

  /// The messages received while nobody reads, each with its size in bytes.
  final Queue<_Unread> _unread = Queue();

  /// The bytes of the messages in [_unread].
  var _unreadBytes = 0;

  /// Whether the messages are over, by a close or by too many unread, so
  /// that [_messages] closes once [_unread] is delivered.
  var _isEnded = false;

  /// The close.
  final Completer<Close> _done = Completer();

  EngineSocket._(this._request);

  /// The messages of the client: a [String] or a [Uint8List] each.
  Stream<Object> get messages => _messages.stream;

  /// The code and the reason the socket closed with, whoever closed.
  Future<Close> get done => _done.future;

  /// Receives [message] from the engine, [size] bytes on the wire, and
  /// closes the socket with 1008 when it is one too many unread.
  void _add({required Object message, required int size}) {
    if (_isEnded) return;
    _unread.add(_Unread(message: message, size: size));
    _unreadBytes += size;
    if (_unread.length > maxUnreadMessages || _unreadBytes > maxUnreadBytes) {
      _isEnded = true;
      _unread.clear();
      _unreadBytes = 0;
      close(code: 1008, reason: 'too many unread messages');
    }
    _deliver();
  }

  /// Hands the unread messages to the route while it listens and is not
  /// paused, and closes [messages] once they are over and all delivered.
  void _deliver() {
    while (_unread.isNotEmpty && _messages.hasListener && !_messages.isPaused) {
      final unread = _unread.removeFirst();
      _unreadBytes -= unread.size;
      _messages.add(unread.message);
    }
    if (_isEnded && _unread.isEmpty && !_messages.isClosed) _messages.close();
  }

  /// Receives the [close] the engine reports.
  void _closed(Close close) {
    _isEnded = true;
    _deliver();
    if (!_done.isCompleted) _done.complete(close);
  }

  /// Sends [message], a [String] as text or a list of bytes as binary.
  ///
  /// Returns [EngineStatus.unknown] once the server stopped, without
  /// reaching the engine.
  EngineStatus send(Object message) {
    final bytes = switch (message) {
      final String text => utf8.encode(text),
      final Uint8List bytes => bytes,
      final List<int> bytes => Uint8List.fromList(bytes),
      _ => throw ArgumentError.value(message, 'message', 'text or bytes'),
    };
    final kind = message is String ? 0 : 1;
    if (_request._worker._isClosed) return EngineStatus.unknown;
    return EngineStatus.of(
      engineSocketSend(
        _request._worker._server,
        _request._id,
        kind,
        bytes.address,
        bytes.length,
      ),
    );
  }

  /// Sends [text], the UTF-8 bytes of a text message, as they are.
  ///
  /// A text that many sockets send, an event of a topic say, is encoded
  /// once by its sender rather than once per socket by [send]. Returns
  /// [EngineStatus.invalid] for bytes that are not UTF-8, and
  /// [EngineStatus.unknown] once the server stopped, without reaching the
  /// engine.
  ///
  /// ```dart
  /// final frame = utf8.encode('{"type":"open"}');
  /// socket.sendUtf8Text(frame);
  /// ```
  EngineStatus sendUtf8Text(Uint8List text) {
    if (_request._worker._isClosed) return EngineStatus.unknown;
    return EngineStatus.of(
      engineSocketSend(
        _request._worker._server,
        _request._id,
        0,
        text.address,
        text.length,
      ),
    );
  }

  /// Closes the socket with [code] and [reason], cut to 123 bytes; [done]
  /// completes once the client answered or five seconds passed; once the
  /// server stopped, the socket is already closed.
  ///
  /// Throws an [ArgumentError] for a [code] a close frame may not carry:
  /// outside 1000 to 4999, or 1004, 1005, 1006 and 1015, which RFC 6455
  /// reserves for what an endpoint reports, never sends.
  void close({int code = 1000, String reason = ''}) {
    if (!_isSendableCloseCode(code)) {
      throw ArgumentError.value(code, 'code', 'a close frame may not carry it');
    }
    if (_request._worker._isClosed) return;
    final bytes = utf8.encode(reason);
    engineSocketClose(
      _request._worker._server,
      _request._id,
      code,
      bytes.address,
      bytes.length,
    );
  }
}

/// A message received while nobody reads, with its size on the wire.
final class _Unread {
  /// The message, a [String] or a [Uint8List].
  final Object message;

  /// Its size in bytes on the wire.
  final int size;

  const _Unread({required this.message, required this.size});
}
