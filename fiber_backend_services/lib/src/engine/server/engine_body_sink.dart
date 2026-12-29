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

/// The body of a streamed answer, written as it goes.
///
/// The engine holds a few chunks the client has not taken yet; past them,
/// [add] waits until there is room, so a client that reads slowly slows
/// the route down instead of piling the body up in memory.
///
/// ```dart
/// final sink = request.respondStream(200, headers: [('content-type', 'text/plain')]);
/// await sink?.add(utf8.encode('first line\n'));
/// await sink?.close();
/// ```
final class EngineBodySink {
  /// The request this body answers.
  final EngineRequest _request;

  /// How many writes were asked and are not finished.
  var _pending = 0;

  /// The end of the last write asked, failed or not, which the next one
  /// waits for while any is pending.
  Future<void> _last = Future<void>.value();

  EngineBodySink._(this._request);

  /// Writes [chunk], waiting while the engine holds as many chunks as it
  /// may.
  ///
  /// Writes asked without waiting for the one before are sent one after
  /// the other, in the order they were asked: the engine has room for one
  /// waiting write per response, so a second one sent while the first
  /// waits would leave the first waiting forever. A write that finds
  /// nothing pending is sent at once.
  ///
  /// Throws an [EngineClosedError] when the client went away or the server
  /// stopped, so a route that produces a long body stops.
  ///
  /// ```dart
  /// await Future.wait([sink.add(header), sink.add(rows)]); // header first
  /// ```
  Future<void> add(List<int> chunk) {
    final bytes = chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
    final written = _pending == 0 ? _write(bytes) : _last.then((_) => _write(bytes));
    _pending++;
    _last = written.then<void>(
      (_) => _pending--,
      onError: (Object _) => _pending--,
    );
    return written;
  }

  /// Writes [bytes], waiting for room each time the engine is full.
  Future<void> _write(Uint8List bytes) async {
    while (true) {
      if (_request._worker._isClosed) throw const EngineClosedError._();
      final written = EngineStatus.of(
        engineWrite(
          _request._worker._server,
          _request._id,
          bytes.address,
          bytes.length,
        ),
      );
      switch (written) {
        case EngineStatus.ok:
          return;
        case EngineStatus.full:
          final room = Completer<void>();
          _request._writable = room;
          await room.future;
        case EngineStatus.closed || EngineStatus.unknown || EngineStatus.invalid || EngineStatus.late:
          _request._forget();
          throw const EngineClosedError._();
      }
    }
  }

  /// Ends the body; once the server stopped, there is nothing left to end.
  Future<void> close() async {
    if (_request._worker._isClosed) return;
    engineEnd(_request._worker._server, _request._id, 0);
    _request._forget();
  }

  /// Breaks the body, so the client sees the answer cut short rather than
  /// a complete one.
  void abort() {
    if (_request._worker._isClosed) return;
    engineEnd(_request._worker._server, _request._id, 1);
    _request._forget();
  }
}
