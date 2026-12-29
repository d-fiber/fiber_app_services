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

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';

/// The operations of `engine_kit::op` this file calls.
abstract final class _Op {
  /// `ACCESS_ENTRY`.
  static const int entry = 0x2201;
}

/// The line the access log writes for one request, as the kit decides it.
///
/// The middleware that measures the request hands its facts over to
/// [accessEntry]; what the line says, the masked query, the level and the
/// text, comes back here.
final class AccessEntry {
  /// Whether the request failed in its handler, which logs it as an error.
  final bool isFailure;

  /// The message of the line, `request answered` or `request failed`.
  final String message;

  /// The path, then the query, if any, with its secrets masked.
  final String path;

  /// The time taken in milliseconds, its microseconds as a fraction.
  final double durationMs;

  /// The request as one line of text, masked.
  final String line;

  /// An entry of the access log.
  const AccessEntry({
    required this.isFailure,
    required this.message,
    required this.path,
    required this.durationMs,
    required this.line,
  });
}

/// The entry of the access log of a request of [method] on [path] and
/// [query], the query without its `?` and empty when there is none, that
/// arrived at [startTime] and took [elapsed], answered with [status] or
/// failed with [error] at [stackTrace].
///
/// ```dart
/// final entry = accessEntry(
///   startTime: DateTime.now(),
///   elapsed: const Duration(milliseconds: 3),
///   method: 'GET',
///   path: '/live',
///   query: 'token=abc',
///   status: 200,
/// );
/// entry.path; // /live?token=[redacted]
/// ```
AccessEntry accessEntry({
  required DateTime startTime,
  required Duration elapsed,
  required String method,
  required String path,
  required String query,
  int? status,
  String? error,
  String? stackTrace,
}) {
  final answer = kitCall(
    op: _Op.entry,
    write: (arguments) {
      arguments
        ..i64(startTime.microsecondsSinceEpoch)
        ..i64(startTime.timeZoneOffset.inSeconds)
        ..i64(elapsed.inMicroseconds)
        ..text(method)
        ..text(path)
        ..text(query);
      if (status != null) {
        arguments
          ..u8(0)
          ..u32(status);
      } else {
        arguments
          ..u8(1)
          ..text(error ?? 'null')
          ..text(stackTrace ?? 'null');
      }
    },
  );
  return AccessEntry(
    isFailure: answer.boolean(),
    message: answer.text(),
    path: answer.text(),
    durationMs: answer.f64(),
    line: answer.text(),
  );
}
