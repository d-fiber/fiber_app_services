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

import 'package:decimal/decimal.dart';
import 'package:fiber_backend_services/src/engine/kit.dart'
    show
        columnBitsProblem,
        columnBlankProblem,
        columnCharactersProblem,
        columnIntProblem,
        columnLengthProblem,
        columnNumericProblem,
        columnOneOfProblem,
        columnRangeProblem;
import 'package:meta/meta.dart';

/// A value that its column cannot hold, found before the write is sent.
///
/// The generated writers throw it, and a table answers it as an `invalid`
/// refusal that names [field], instead of the error Postgres would give,
/// which names a column the client does not know and, for a `numeric` with
/// too many decimals, does not come at all: Postgres rounds.
@internal
final class ColumnValueError implements Exception {
  /// The Dart name of the field whose value does not fit.
  final String field;

  /// The reason the value does not fit, in words a client can read, such
  /// as `holds at most 20 characters, not 24`.
  final String message;

  /// An error on [field], which [message] explains.
  const ColumnValueError({required this.field, required this.message});

  @override
  String toString() => 'ColumnValueError: $field $message';
}

/// [value], a text of at most [length] characters, for a `varchar` or a
/// `char` column.
///
/// Throws a [ColumnValueError] on [field] past [length], counted in
/// characters as Postgres counts them, not in UTF-16 units.
///
/// ```dart
/// pgLimitLength(value: '𝔸𝔹', length: 2, field: 'code'); // '𝔸𝔹', two characters in four UTF-16 units
/// pgLimitLength(value: '𝔸𝔹𝔸', length: 2, field: 'code'); // throws
/// ```
T pgLimitLength<T extends String>({required T value, required int length, required String field}) => _checked(
  value: value,
  field: field,
  problem: columnLengthProblem(value: value, length: length),
);

/// [value], a number of at most [precision] digits with at most [scale]
/// after the point, for a `numeric(precision, scale)` column.
///
/// Throws a [ColumnValueError] on [field] for a text that is not a number,
/// for too many digits before the point, which Postgres refuses, and for
/// too many after it, which Postgres would round without a word.
T pgLimitNumeric<T extends String>(
  T value,
  int precision,
  int scale,
  String field,
) => _checked(
  value: value,
  field: field,
  problem: columnNumericProblem(value: value, precision: precision, scale: scale),
);

/// [value], for a `numeric` column of [precision] digits, [scale] of them
/// after the point, checked as [pgLimitNumeric] checks its text.
///
/// Throws a [ColumnValueError] naming [field] for a value it cannot hold.
Decimal pgLimitDecimal({
  required Decimal value,
  required int precision,
  required int scale,
  required String field,
}) {
  pgLimitNumeric(value.toString(), precision, scale, field);
  return value;
}

/// [value], a string of `0` and `1`, for a `bit` column of exactly
/// [length] bits when [isExact], or a `bit varying` column of at most
/// [length] bits, any length when null.
///
/// Throws a [ColumnValueError] on [field] otherwise.
T pgLimitBits<T extends String>({
  required T value,
  required int? length,
  required String field,
  bool isExact = false,
}) => _checked(
  value: value,
  field: field,
  problem: columnBitsProblem(value: value, length: length, isExact: isExact),
);

/// [value], an integer that fits in [bits] bits, for a `smallint` (16) or
/// an `integer` (32) column.
///
/// Throws a [ColumnValueError] on [field] otherwise.
T pgLimitInt<T extends int>({required T value, required int bits, required String field}) => _checked(
  value: value,
  field: field,
  problem: columnIntProblem(value: value, bits: bits),
);

/// [value], checked against the bounds [min] and [max] of the `Check` of
/// its column before it is sent.
///
/// Throws a [ColumnValueError] naming [field] for a value out of bounds.
T pgCheckRange<T extends num>({required T value, required num? min, required num? max, required String field}) =>
    _checked(
      value: value,
      field: field,
      problem: columnRangeProblem(value: value, min: min, max: max),
    );

/// [value], checked to be one of [values], the check `oneOf` of its
/// column.
///
/// Throws a [ColumnValueError] naming [field] for another value.
T pgCheckOneOf<T extends String>({required T value, required List<String> values, required String field}) => _checked(
  value: value,
  field: field,
  problem: columnOneOfProblem(value: value, values: values),
);

/// [value], checked to hold something other than spaces, the
/// check `notBlank` of its column.
///
/// Throws a [ColumnValueError] naming [field] for a blank text.
T pgCheckNotBlank<T extends String>({required T value, required String field}) =>
    _checked(value: value, field: field, problem: columnBlankProblem(value));

/// [value], checked to hold from [min] to [max] characters, the
/// check `length` of its column, counted as Postgres counts them.
///
/// Throws a [ColumnValueError] naming [field] for a text out of bounds.
T pgCheckLength<T extends String>({required T value, required int min, required int max, required String field}) =>
    _checked(
      value: value,
      field: field,
      problem: columnCharactersProblem(value: value, min: min, max: max),
    );

/// [value], checked to match [pattern], the check `matches` of its
/// column; Postgres checks it again with its own reading of the pattern.
///
/// Throws a [ColumnValueError] naming [field] for a text that does not
/// match.
T pgCheckMatches<T extends String>({required T value, required String pattern, required String field}) {
  if (!RegExp(pattern).hasMatch(value)) {
    throw ColumnValueError(field: field, message: 'matches $pattern');
  }
  return value;
}

/// [value], when the kit found no [problem] with it.
///
/// Throws a [ColumnValueError] naming [field] with the [problem] otherwise.
T _checked<T>({required T value, required String field, required String? problem}) {
  if (problem != null) throw ColumnValueError(field: field, message: problem);
  return value;
}
