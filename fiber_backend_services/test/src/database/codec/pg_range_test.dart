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

import 'package:fiber_backend_services/fiber_backend_services.dart';
import 'package:test/test.dart';

Object? _throughJson(Object? value) => jsonDecode(jsonEncode(value));

void main() {
  test('reads back every range it writes, through JSON', () {
    for (final each in [
      const _RoundTrip(range: PgRange(lower: 1, upper: 10), encode: pgEncodeIntRange, decode: pgDecodeIntRange),
      const _RoundTrip(range: PgRange<int>.empty(), encode: pgEncodeIntRange, decode: pgDecodeIntRange),
      const _RoundTrip(
        range: PgRange(lower: null, upper: 5, isUpperInclusive: true),
        encode: pgEncodeIntRange,
        decode: pgDecodeIntRange,
      ),
      _RoundTrip(
        range: PgRange(lower: Decimal.parse('1.50'), upper: Decimal.parse('2.25')),
        encode: pgEncodeNumericRange,
        decode: pgDecodeNumericRange,
      ),
      _RoundTrip(
        range: PgRange(lower: DateTime.utc(2026, 10), upper: DateTime.utc(2026, 10, 5)),
        encode: pgEncodeDateRange,
        decode: pgDecodeDateRange,
      ),
      _RoundTrip(
        range: PgRange(lower: DateTime.utc(2026, 10, 1, 9, 30), upper: null),
        encode: pgEncodeTimestampRange,
        decode: pgDecodeTimestampRange,
      ),
      _RoundTrip(
        range: PgRange(
          lower: DateTime.utc(2026, 10, 1, 9, 0, 0, 500),
          upper: DateTime.utc(2026, 10, 2),
          isLowerInclusive: false,
        ),
        encode: pgEncodeTimestamptzRange,
        decode: pgDecodeTimestamptzRange,
      ),
    ]) {
      final range = each.range;
      final encode = each.encode;
      final decode = each.decode;
      final written = Function.apply(encode, [range]);
      expect(
        Function.apply(decode, [_throughJson(written)]),
        range,
        reason: 'written as $written',
      );
    }
  });

  test('reads a range as Postgres writes it, in any time zone', () {
    expect(pgDecodeIntRange('[1,11)'), const PgRange(lower: 1, upper: 11));
    expect(pgDecodeIntRange('(,6)'), const PgRange<int>(lower: null, upper: 6));
    expect(pgDecodeIntRange('empty').isEmpty, isTrue);
    expect(
      pgDecodeTimestamptzRange(
        '["2026-10-01 11:00:00.5+02","2026-10-02 09:00:00+00")',
      ),
      PgRange(
        lower: DateTime.utc(2026, 10, 1, 9, 0, 0, 500),
        upper: DateTime.utc(2026, 10, 2, 9),
      ),
    );
  });

  test('refuses a text that is not a range, and a bound at infinity', () {
    for (final text in ['', '1,10', '[1,10', 'full']) {
      expect(
        () => pgDecodeIntRange(text),
        throwsFormatException,
        reason: text,
      );
    }
    expect(
      () => pgDecodeTimestamptzRange('[-infinity,"2026-10-01 09:00:00+00")'),
      throwsFormatException,
    );
  });
}

/// A range, and the functions that write it and read it back.
final class _RoundTrip {
  final Object range;
  final Function encode;
  final Function decode;

  const _RoundTrip({required this.range, required this.encode, required this.decode});
}
