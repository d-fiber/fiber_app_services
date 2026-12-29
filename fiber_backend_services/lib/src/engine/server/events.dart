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

/// The kinds of event a worker receives, as `engine_host::event` numbers them.
abstract final class _Event {
  /// A request routed to Dart.
  static const request = 1;

  /// A chunk of a body Dart asked for.
  static const bodyChunk = 2;

  /// The end of a body.
  static const bodyEnd = 3;

  /// A body that cannot be read whole.
  static const bodyError = 4;

  /// A full streamed response has room again.
  static const writable = 5;

  /// A text message of a socket.
  static const socketText = 6;

  /// A binary message of a socket.
  static const socketBinary = 7;

  /// The close of a socket.
  static const socketClosed = 8;

  /// A line to log.
  static const log = 9;

  /// Events wait, to take all at once.
  static const wake = 11;
}

/// Where a failure of a route or of an event goes when the host gives no
/// `onError`: its standard error, the error then its stack.
void _writeError(Object error, StackTrace stackTrace) => stderr.writeln('$error\n$stackTrace');

/// Hands [error] and [stackTrace] to [onError], and to [_writeError] what
/// [onError] itself throws, so that no failure reaches the zone of the
/// callback, where it would end the isolate.
void _report({
  required void Function(Object error, StackTrace stackTrace) onError,
  required Object error,
  required StackTrace stackTrace,
}) {
  try {
    onError(error, stackTrace);
  } on Object catch (failure, trace) {
    _writeError(failure, trace);
  }
}

/// Takes every event waiting for the worker numbered [worker] of [server]
/// and hands each to [handle], in order, with its bytes, which are freed
/// once [handle] returns, as [forEachEvent] reads them.
///
/// What [handle] throws goes to [onError], and the next event is handled
/// all the same; a batch cut short reports its [FormatException] to
/// [onError] once its whole events are handled.
void _drain({
  required Pointer<Void> server,
  required int worker,
  required void Function(int kind, int id, Uint8List bytes) handle,
  required void Function(Object error, StackTrace stackTrace) onError,
}) {
  final length = malloc<IntPtr>();
  try {
    final data = engineWorkerTake(server, worker, length);
    if (data == nullptr) return;
    final size = length.value;
    try {
      forEachEvent(
        batch: data.asTypedList(size),
        handle: (kind, id, bytes) {
          try {
            handle(kind, id, bytes);
          } on Object catch (error, stackTrace) {
            _report(onError: onError, error: error, stackTrace: stackTrace);
          }
        },
      );
    } on FormatException catch (error, stackTrace) {
      _report(onError: onError, error: error, stackTrace: stackTrace);
    } finally {
      engineFree(data, size);
    }
  } finally {
    malloc.free(length);
  }
}
