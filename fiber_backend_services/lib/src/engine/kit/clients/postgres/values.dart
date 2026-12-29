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

import 'dart:typed_data';

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';

/// The operations of `engine_kit::op` this file calls.
abstract final class _Op {
  /// `VALUE_DECODE`.
  static const int decode = 0x3101;

  /// `VALUE_ENCODE_BYTEA`.
  static const int encodeBytea = 0x3102;
}

/// The kinds of `VALUE_DECODE`, numbered as `engine_kit::clients::postgres::values::Kind`.
abstract final class _Kind {
  static const int timestamptz = 0;
  static const int timestamp = 1;
  static const int date = 2;
  static const int time = 3;
  static const int interval = 4;
  static const int bytea = 5;
  static const int macAddress = 9;
}

/// The kinds of range columns [readPostgresRange] reads.
enum PostgresRangeKind {
  /// `daterange`, its bounds days at midnight UTC.
  days(6),

  /// `tsrange`, its bounds taken as UTC.
  timestamps(7),

  /// `tstzrange`, its bounds in UTC.
  instants(8);

  final int _number;

  const PostgresRangeKind(this._number);
}

/// The answer of `VALUE_DECODE` on [text] of [kind].
KitReader _decode({required int kind, required String text}) => kitCall(
  op: _Op.decode,
  write: (arguments) => arguments
    ..u8(kind)
    ..text(text),
);

/// A text the kit wrote by its UTF-16 code units, little-endian, which
/// keep a leading byte order mark and a lone surrogate as they were.
String _units(KitReader answer) {
  final bytes = answer.bytes();
  return String.fromCharCodes([
    for (var index = 0; index + 1 < bytes.length; index += 2) bytes[index] | bytes[index + 1] << 8,
  ]);
}

/// The failure the kit described, thrown as the reading threw it: [text]
/// is the text read.
Never _throw({required KitReader answer, required String text}) {
  final tag = answer.u8();
  switch (tag) {
    case 4:
      throw UnsupportedError(answer.text());
    case 5:
      final value = answer.i64();
      final min = answer.i64();
      final max = answer.i64();
      throw RangeError.range(value, min, max, answer.text());
  }
  final message = answer.text();
  final source = switch (tag) {
    0 => text,
    1 => '$text${answer.text()}',
    2 => text.substring(answer.u32(), answer.u32()),
    _ => _units(answer),
  };
  final offset = answer.boolean() ? answer.i64() : null;
  throw FormatException(message, source, offset);
}

/// The greatest number of microseconds of a `DateTime` from the epoch.
const int _maxMicros = 8640000000000000000;

/// The eight parts of a time without a zone the kit wrote: year, month,
/// day, hour, minute, second, millisecond, microsecond.
List<int> _parts(KitReader answer) => [for (var index = 0; index < 8; index++) answer.i64()];

/// The microseconds of 400 years, after which the days of the week and
/// the leap years come back, and with them the local offsets the Dart
/// runtime gives a year past 2037.
const int _fourCenturies = 146097 * Duration.microsecondsPerDay;

/// The instant in UTC of a time without a zone placed in the local time of
/// this process, as `DateTime.parse(source).toUtc()` places it: the
/// [parts] the kit read, and [asUtc] their microseconds as if they were
/// UTC, which the kit found within a day of the range of a `DateTime`.
///
/// A time within a day of that range is placed 400 years nearer, where its
/// offset is the same and the `DateTime` exists, then moved back and
/// checked.
DateTime _local({required List<int> parts, required int asUtc, required String source}) {
  final shift = asUtc.abs() <= _maxMicros - Duration.microsecondsPerDay ? 0 : (asUtc > 0 ? -400 : 400);
  final placed = DateTime(parts[0] + shift, parts[1], parts[2], parts[3], parts[4], parts[5], parts[6], parts[7]);
  final micros = placed.microsecondsSinceEpoch - shift ~/ 400 * _fourCenturies;
  if (micros.abs() > _maxMicros) throw FormatException('Time out of range', source);
  return DateTime.fromMicrosecondsSinceEpoch(micros, isUtc: true);
}

/// The instant of [kind] in [text], in UTC.
DateTime _instant({required int kind, required String text}) {
  final answer = _decode(kind: kind, text: text);
  return switch (answer.u8()) {
    0 => DateTime.fromMicrosecondsSinceEpoch(answer.i64(), isUtc: true),
    1 => _local(parts: _parts(answer), asUtc: answer.i64(), source: text),
    _ => _throw(answer: answer, text: text),
  };
}

/// The instant of a `timestamptz` value as `to_jsonb` writes it, in UTC
/// whatever the zone of the session that wrote it.
///
/// A text without a zone is read in the local time of this process. A
/// year before the era is its proleptic year, 1 BC the year 0 and 44 BC
/// the year -43, and an offset with seconds, the local mean time Postgres
/// writes before a zone took its standard time, moves the instant to the
/// second.
///
/// Throws a [FormatException] for a text `DateTime.parse` does not read,
/// and for `infinity` or `-infinity`, which no `DateTime` holds, with the
/// message `infinity is not a DateTime`.
///
/// ```dart
/// readPostgresTimestamptz('2026-10-01T09:30:00+02:00'); // 2026-10-01 07:30:00.000Z
/// readPostgresTimestamptz('1900-01-01T00:09:21+00:09:21'); // 1900-01-01 00:00:00.000Z
/// readPostgresTimestamptz('0044-03-15T12:00:00+00:00 BC'); // -0043-03-15 12:00:00.000Z
/// ```
DateTime readPostgresTimestamptz(String text) => _instant(kind: _Kind.timestamptz, text: text);

/// The instant of a `timestamp` value, which has no zone and is taken as
/// UTC.
///
/// ```dart
/// readPostgresTimestamp('2026-10-01T09:30:00'); // 2026-10-01 09:30:00.000Z
/// ```
DateTime readPostgresTimestamp(String text) => _instant(kind: _Kind.timestamp, text: text);

/// Midnight UTC of a `date` value.
///
/// ```dart
/// readPostgresDate('2026-10-01'); // 2026-10-01 00:00:00.000Z
/// ```
DateTime readPostgresDate(String text) => _instant(kind: _Kind.date, text: text);

/// The microseconds of [kind] in [text].
Duration _micros({required int kind, required String text}) {
  final answer = _decode(kind: kind, text: text);
  return answer.u8() == 2 ? Duration(microseconds: answer.i64()) : _throw(answer: answer, text: text);
}

/// The time since midnight of a `time` value, `10:30:00.5`, moved to UTC
/// when it carries an offset, `10:30:00+02` or `10:30:00+05:30:15`.
///
/// Throws a [FormatException] for any other text.
///
/// ```dart
/// readPostgresTime('10:30:00+02'); // 8:30:00.000000
/// ```
Duration readPostgresTime(String text) => _micros(kind: _Kind.time, text: text);

/// The length of an `interval` value in days, hours, minutes and seconds,
/// as Postgres writes it under every `IntervalStyle`: `postgres`
/// (`1 day 02:00:03.5`, `-1 days +00:00:01`, `180.0 seconds`),
/// `sql_standard` (`1 2:00:03.5`), `postgres_verbose`
/// (`@ 1 day 2 hours 3.5 secs ago`) and `iso_8601` (`P1DT2H3.5S`).
///
/// Throws a [FormatException] for an interval in years (`An interval in
/// years has no fixed length`) or in months (`An interval in months has no
/// fixed length`), the first unit named deciding, for `infinity` (`infinity
/// is not a Duration`), and for any text it does not read entirely.
///
/// ```dart
/// readPostgresInterval('1 day 02:00:03.5'); // 26:00:03.500000
/// readPostgresInterval('P1DT2H3.5S'); // 26:00:03.500000
/// ```
Duration readPostgresInterval(String text) => _micros(kind: _Kind.interval, text: text);

/// The bytes of a `bytea` value, `\x` and hexadecimal.
///
/// ```dart
/// readPostgresBytea(r'\xdead'); // [222, 173]
/// ```
Uint8List readPostgresBytea(String text) {
  final answer = _decode(kind: _Kind.bytea, text: text);
  return answer.u8() == 3 ? answer.bytes() : _throw(answer: answer, text: text);
}

/// The address of a network card in the one form Postgres writes, from
/// six or eight bytes in hexadecimal separated by colons, dashes or
/// nothing.
///
/// Throws a [FormatException] for any other text.
///
/// ```dart
/// readMacAddress('08-00-2B-01-02-03'); // 08:00:2b:01:02:03
/// ```
String readMacAddress(String text) {
  final answer = _decode(kind: _Kind.macAddress, text: text);
  return answer.u8() == 4 ? answer.text() : _throw(answer: answer, text: text);
}

/// [bytes] as a `bytea` value, `\x` and lowercase hexadecimal.
///
/// ```dart
/// writePostgresBytea(Uint8List.fromList([222, 173])); // \xdead
/// ```
String writePostgresBytea(Uint8List bytes) =>
    kitCall(op: _Op.encodeBytea, write: (arguments) => arguments.bytes(bytes)).text();

/// A range of days or of instants as [readPostgresRange] reads it, whose
/// bounds are read in order, the lower one first, as a failure of the
/// lower bound comes before one of the upper bound.
final class PostgresRangeReading {
  final KitReader _answer;
  final String _text;

  /// Whether the range holds nothing.
  final bool isEmpty;

  /// Whether the lower bound belongs to the range, as written.
  final bool isLowerInclusive;

  /// Whether the upper bound belongs to the range, as written.
  final bool isUpperInclusive;

  PostgresRangeReading._({required this._answer, required this._text, required this.isEmpty})
    : isLowerInclusive = !isEmpty && _answer.boolean(),
      isUpperInclusive = !isEmpty && _answer.boolean();

  /// The lower bound in UTC, or null for an open side.
  ///
  /// Read it before [upper].
  DateTime? get lower => _bound();

  /// The upper bound in UTC, or null for an open side.
  ///
  /// Throws the failure of the upper bound.
  DateTime? get upper => _bound();

  DateTime? _bound() => switch (_answer.u8()) {
    0 => null,
    1 => DateTime.fromMicrosecondsSinceEpoch(_answer.i64(), isUtc: true),
    2 => _localBound(),
    _ => _throw(answer: _answer, text: _text),
  };

  DateTime _localBound() {
    final parts = _parts(_answer);
    final asUtc = _answer.i64();
    return _local(parts: parts, asUtc: asUtc, source: _units(_answer));
  }
}

/// The range of [kind] Postgres writes as [text]: `[2026-10-01,2026-11-01)`,
/// `(,"2026-10-01 09:00:00")` or `empty`.
///
/// Throws a [FormatException] for any other text, for a bound at
/// `infinity`, which no Dart value holds, and for a bound its kind does
/// not read.
///
/// ```dart
/// final range = readPostgresRange('[2026-10-01,2026-11-01)', kind: PostgresRangeKind.days);
/// range.lower; // 2026-10-01 00:00:00.000Z
/// range.upper; // 2026-11-01 00:00:00.000Z
/// ```
PostgresRangeReading readPostgresRange(String text, {required PostgresRangeKind kind}) {
  final answer = _decode(kind: kind._number, text: text);
  return switch (answer.u8()) {
    5 => PostgresRangeReading._(answer: answer, text: text, isEmpty: true),
    6 => PostgresRangeReading._(answer: answer, text: text, isEmpty: false),
    _ => _throw(answer: answer, text: text),
  };
}
