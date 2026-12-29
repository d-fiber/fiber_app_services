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

import 'package:fiber_backend_services/fiber_backend_services.dart';
import 'package:test/test.dart';

Matcher _refusedOn({required String field, required String reason}) => throwsA(
  isA<Object>().having(
    (error) => '$error',
    'message',
    allOf(contains(field), contains(reason)),
  ),
);

void main() {
  test('counts the length of a text in characters, not UTF-16 units', () {
    expect(pgLimitLength(value: 'émoji 🙂', length: 7, field: 'name'), 'émoji 🙂');
    expect(
      () => pgLimitLength(value: 'abcd', length: 3, field: 'code'),
      _refusedOn(field: 'code', reason: 'at most 3 characters, not 4'),
    );
  });

  test('keeps a numeric to its digits on each side of the point', () {
    for (final value in ['12.34', '-12.3', '0012.34', '.5', '7', 'NaN']) {
      expect(pgLimitNumeric(value, 4, 2, 'price'), value);
    }
    expect(
      () => pgLimitNumeric('123.4', 4, 2, 'price'),
      _refusedOn(field: 'price', reason: 'at most 2 digits before the point'),
    );
    expect(
      () => pgLimitNumeric('1.234', 4, 2, 'price'),
      _refusedOn(field: 'price', reason: 'at most 2 digits after the point'),
    );
    for (final value in ['', '.', '1e3', '1,5', 'twelve']) {
      expect(
        () => pgLimitNumeric(value, 4, 2, 'price'),
        _refusedOn(field: 'price', reason: 'is not a number'),
        reason: value,
      );
    }
  });

  test('keeps bits to 0 and 1 and to their length', () {
    expect(pgLimitBits(value: '1010', length: 4, field: 'bits', isExact: true), '1010');
    expect(pgLimitBits(value: '10', length: 4, field: 'bits'), '10');
    expect(pgLimitBits(value: '10', length: null, field: 'bits'), '10');
    expect(
      () => pgLimitBits(value: '10', length: 4, field: 'bits', isExact: true),
      _refusedOn(field: 'bits', reason: 'exactly 4 bits'),
    );
    expect(
      () => pgLimitBits(value: '10101', length: 4, field: 'bits'),
      _refusedOn(field: 'bits', reason: 'at most 4 bits'),
    );
    expect(
      () => pgLimitBits(value: '102', length: null, field: 'bits'),
      _refusedOn(field: 'bits', reason: '0 and 1'),
    );
  });

  test('keeps an integer to its column', () {
    expect(pgLimitInt(value: 32767, bits: 16, field: 'small'), 32767);
    expect(pgLimitInt(value: -32768, bits: 16, field: 'small'), -32768);
    expect(() => pgLimitInt(value: 32768, bits: 16, field: 'small'), _refusedOn(field: 'small', reason: '32767'));
    expect(
      () => pgLimitInt(value: 1 << 31, bits: 32, field: 'count'),
      _refusedOn(field: 'count', reason: '2147483647'),
    );
  });

  test('checks the typed rule of a column before it is sent', () {
    expect(pgCheckRange(value: 5, min: 0, max: 10, field: 'total'), 5);
    expect(
      () => pgCheckRange(value: -1, min: 0, max: null, field: 'total'),
      _refusedOn(field: 'total', reason: 'is at least 0'),
    );
    expect(
      () => pgCheckRange(value: 11, min: null, max: 10, field: 'total'),
      _refusedOn(field: 'total', reason: 'is at most 10'),
    );
    expect(pgCheckOneOf(value: 'card', values: ['card', 'cash'], field: 'method'), 'card');
    expect(
      () => pgCheckOneOf(value: 'gold', values: ['card', 'cash'], field: 'method'),
      _refusedOn(field: 'method', reason: 'is one of card, cash'),
    );
    expect(
      () => pgCheckNotBlank(value: '  ', field: 'name'),
      _refusedOn(field: 'name', reason: 'is not blank'),
    );
    expect(
      pgCheckLength(value: 'héllo', min: 2, max: 5, field: 'code'),
      'héllo',
      reason: 'counted in characters',
    );
    expect(
      () => pgCheckLength(value: 'a', min: 2, max: 5, field: 'code'),
      _refusedOn(field: 'code', reason: 'holds 2 to 5 characters'),
    );
    expect(pgCheckMatches(value: 'card_1', pattern: r'^card_[0-9]+$', field: 'cardId'), 'card_1');
    expect(
      () => pgCheckMatches(value: 'visa', pattern: r'^card_[0-9]+$', field: 'cardId'),
      _refusedOn(field: 'cardId', reason: r'matches ^card_[0-9]+$'),
    );
  });
}
