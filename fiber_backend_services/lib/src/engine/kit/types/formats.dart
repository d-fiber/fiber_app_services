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

import 'dart:convert';

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';

/// The operations of `engine_kit::op` this file calls.
abstract final class _Op {
  /// `CURSOR_ENCODE`.
  static const int cursorEncode = 0x1E01;

  /// `CURSOR_DECODE`.
  static const int cursorDecode = 0x1E02;

  /// `REFUSAL_BODY`.
  static const int refusalBody = 0x1E10;

  /// `LOG_LINE`.
  static const int logLine = 0x1E20;

  /// `ENVELOPE_WRITE`.
  static const int envelopeWrite = 0x1E30;

  /// `ENVELOPE_READ`.
  static const int envelopeRead = 0x1E31;

  /// `ENVELOPE_START`.
  static const int envelopeStart = 0x1E32;
}

/// The cursor of a keyset page for [values], those of the sort columns of
/// the last row, in the canonical form of `engine_kit`: a whole float is
/// written as an integer, so `1.0` and `1` give one cursor.
///
/// ```dart
/// keysetCursor(['ada', 1.0, true]); // WyJhZGEiLDEsdHJ1ZV0=
/// ```
String keysetCursor(List<Object?> values) =>
    kitCall(op: _Op.cursorEncode, write: (arguments) => arguments.text(jsonEncode(values))).text();

/// The [count] values [cursor] holds, or null for a cursor `engine_kit`
/// did not write: one that does not read, holds another count, or holds a
/// null, an object or a list.
///
/// ```dart
/// keysetValues(cursor: 'WyJhZGEiLDEsdHJ1ZV0=', count: 3); // [ada, 1, true]
/// ```
List<Object?>? keysetValues({required String cursor, required int count}) {
  final values = kitCall(
    op: _Op.cursorDecode,
    write: (arguments) => arguments
      ..text(cursor)
      ..u32(count),
  ).optionalText();
  return values == null ? null : jsonDecode(values) as List<Object?>;
}

/// The answer of a refusal, as `engine_kit` writes it.
final class RefusalAnswer {
  /// The HTTP status of the kind.
  final int status;

  /// The JSON body, `{"error":{"kind":...,"message":...}}`.
  final String body;

  /// The `Retry-After` header, whole seconds rounded up, when a wait was
  /// given.
  final String? retryAfter;

  /// The answer of [status] with [body], and the `Retry-After` of a wait.
  const RefusalAnswer({required this.status, required this.body, required this.retryAfter});
}

/// The answer of a refusal of [kind], the name its body carries, with
/// [message], the [field] at fault and the wait [retryAfter].
///
/// Throws a [KitFailure] for a kind `engine_kit` does not know.
///
/// ```dart
/// refusalAnswer(kind: 'conflict', message: 'taken').body; // {"error":{"kind":"conflict","message":"taken"}}
/// ```
RefusalAnswer refusalAnswer({required String kind, required String message, String? field, Duration? retryAfter}) {
  final answer = kitCall(
    op: _Op.refusalBody,
    write: (arguments) {
      arguments
        ..text(kind)
        ..text(message)
        ..optionalText(field);
      if (retryAfter == null) {
        arguments.u8(0);
      } else {
        arguments
          ..u8(1)
          ..i64(retryAfter.inMilliseconds);
      }
    },
  );
  return RefusalAnswer(status: answer.u32(), body: answer.text(), retryAfter: answer.optionalText());
}

/// The line `engine_kit` writes for a log entry, as JSON when [isJson] is
/// true and as text otherwise.
///
/// The fields keep their order. A value is written by its type: `null`,
/// a [bool], an [int], a [double], a [String], a [DateTime] as an instant,
/// a [Duration], a [List] or a [Map] of them, and anything else as its
/// [Object.toString]. The kit masks every secret, renames a field that
/// takes a name of the entry, and writes the instants and durations in one
/// format.
///
/// ```dart
/// logLine(json: true, severity: 'INFO', time: DateTime.utc(2026), scope: 'app', message: 'saved');
/// // {"severity":"INFO","time":"2026-01-01T00:00:00.000Z","scope":"app","message":"saved"}
/// ```
String logLine({
  required bool isJson,
  required String severity,
  required DateTime time,
  required String scope,
  required String message,
  String? requestId,
  String? traceId,
  String? spanId,
  Map<String, Object?> fields = const {},
  String? error,
  String? stackTrace,
}) => kitCall(
  op: _Op.logLine,
  write: (arguments) {
    arguments
      ..u8(isJson ? 1 : 0)
      ..text(severity)
      ..i64(time.microsecondsSinceEpoch)
      ..text(scope)
      ..text(message)
      ..optionalText(requestId);
    if (traceId == null || spanId == null) {
      arguments.u8(0);
    } else {
      arguments
        ..u8(1)
        ..text(traceId)
        ..text(spanId);
    }
    arguments.u32(fields.length);
    for (final MapEntry(:key, :value) in fields.entries) {
      arguments.text(key);
      _writeValue(arguments: arguments, value: value);
    }
    arguments
      ..optionalText(error)
      ..optionalText(stackTrace);
  },
).text();

/// Writes [value] as a value of a log entry.
void _writeValue({required KitWriter arguments, required Object? value}) {
  switch (value) {
    case null:
      arguments.u8(0);
    case final bool isFlag:
      arguments
        ..u8(1)
        ..u8(isFlag ? 1 : 0);
    case final int number:
      arguments
        ..u8(2)
        ..i64(number);
    case final double number:
      arguments
        ..u8(3)
        ..f64(number);
    case final String text:
      arguments
        ..u8(4)
        ..text(text);
    case final DateTime instant:
      arguments
        ..u8(5)
        ..i64(instant.microsecondsSinceEpoch);
    case final Duration duration:
      arguments
        ..u8(6)
        ..i64(duration.inMicroseconds);
    case final List<Object?> items:
      arguments
        ..u8(7)
        ..u32(items.length);
      for (final item in items) {
        _writeValue(arguments: arguments, value: item);
      }
    case final Map<Object?, Object?> entries:
      arguments
        ..u8(8)
        ..u32(entries.length);
      for (final MapEntry(:key, :value) in entries.entries) {
        arguments.text('$key');
        _writeValue(arguments: arguments, value: value);
      }
    default:
      arguments
        ..u8(9)
        ..text(_textOf(value));
  }
}

/// The text of [value], or a note when its [Object.toString] throws.
String _textOf(Object value) {
  try {
    return value.toString();
  } on Object {
    return '${value.runtimeType} (its toString threw)';
  }
}

/// The body of the envelope of the job [id] on [attempt], with [data], the
/// JSON of its data, as `engine_kit` writes it.
String envelopeBody({required String id, required int attempt, required String data}) => kitCall(
  op: _Op.envelopeWrite,
  write: (arguments) => arguments
    ..text(id)
    ..i64(attempt)
    ..text(data),
).text();

/// The envelope of a job read back.
final class EnvelopeRead {
  /// The identifier of the job.
  final String id;

  /// The attempt, from 1.
  final int attempt;

  /// The JSON of the data.
  final String data;

  /// The envelope of the job [id] on [attempt] with [data].
  const EnvelopeRead({required this.id, required this.attempt, required this.data});
}

/// The envelope [body] holds, or null when it holds none.
EnvelopeRead? envelopeOf(String body) {
  final answer = kitCall(op: _Op.envelopeRead, write: (arguments) => arguments.text(body));
  if (!answer.boolean()) return null;
  return EnvelopeRead(id: answer.text(), attempt: answer.i64(), data: answer.text());
}

/// The start of every body of the job [id].
String envelopeStart(String id) => kitCall(op: _Op.envelopeStart, write: (arguments) => arguments.text(id)).text();
