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

import 'package:fiber_backend_services/src/engine/kit.dart';
import 'package:test/test.dart';

const RateRule k = RateRule(
  limit: 3,
  window: Duration(seconds: 10),
  penalty: Duration(milliseconds: 100),
  maxPenalty: Duration(seconds: 1),
  strikeMemory: Duration(seconds: 30),
);

const RateRule c = RateRule(
  limit: 7,
  window: Duration(seconds: 1),
  penalty: Duration(milliseconds: 3),
  maxPenalty: Duration(days: 1),
  strikeMemory: Duration(days: 1),
);

/// One call of the limiter at [now] and what it answered, [expected].
final class Decided {
  final int now;
  final String operation;
  final RateRule rule;
  final String key;
  final String expected;

  const Decided({
    required this.now,
    required this.operation,
    required this.rule,
    required this.key,
    required this.expected,
  });
}

const List<Decided> decidedInDart = [
  Decided(now: 1000, operation: 'peek', rule: k, key: 'k:x', expected: 'A3'),
  Decided(now: 1000, operation: 'hit', rule: k, key: 'k:x', expected: 'A2'),
  Decided(now: 1001, operation: 'hit', rule: k, key: 'k:x', expected: 'A1'),
  Decided(now: 2000, operation: 'peek', rule: k, key: 'k:x', expected: 'A1'),
  Decided(now: 2500, operation: 'hit', rule: k, key: 'k:x', expected: 'A0'),
  Decided(now: 3000, operation: 'hit', rule: k, key: 'k:x', expected: 'L100000'),
  Decided(now: 3000, operation: 'peek', rule: k, key: 'k:x', expected: 'L100000'),
  Decided(now: 50000, operation: 'hit', rule: k, key: 'k:x', expected: 'L53000'),
  Decided(now: 150000, operation: 'hit', rule: k, key: 'k:x', expected: 'A2'),
  Decided(now: 150001, operation: 'hit', rule: k, key: 'k:x', expected: 'A1'),
  Decided(now: 3500000, operation: 'hit', rule: k, key: 'k:x', expected: 'A1'),
  Decided(now: 3500001, operation: 'hit', rule: k, key: 'k:x', expected: 'A0'),
  Decided(now: 3500002, operation: 'hit', rule: k, key: 'k:x', expected: 'L200000'),
  Decided(now: 3500003, operation: 'refund', rule: k, key: 'k:x', expected: 'R'),
  Decided(now: 3500004, operation: 'hit', rule: k, key: 'k:x', expected: 'L199998'),
  Decided(now: 3500005, operation: 'hit', rule: k, key: 'k:x', expected: 'L199997'),
  Decided(now: 3500006, operation: 'refund', rule: k, key: 'k:x', expected: 'R'),
  Decided(now: 3500007, operation: 'peek', rule: k, key: 'k:x', expected: 'L199995'),
  Decided(now: 3900000, operation: 'hit', rule: k, key: 'k:x', expected: 'A2'),
  Decided(now: 3900001, operation: 'hit', rule: k, key: 'k:x', expected: 'A1'),
  Decided(now: 5000000, operation: 'hit', rule: k, key: 'k:x', expected: 'A0'),
  Decided(now: 5000001, operation: 'peek', rule: k, key: 'k:x', expected: 'L2233333'),
  Decided(now: 40000000, operation: 'hit', rule: k, key: 'k:x', expected: 'A2'),
  Decided(now: 40000001, operation: 'hit', rule: k, key: 'k:x', expected: 'A1'),
  Decided(now: 40000002, operation: 'hit', rule: k, key: 'k:x', expected: 'A0'),
  Decided(now: 40000003, operation: 'hit', rule: k, key: 'k:x', expected: 'L100000'),
  Decided(now: 40000004, operation: 'peek', rule: k, key: 'k:y', expected: 'A3'),
  Decided(now: 40000005, operation: 'refund', rule: k, key: 'k:y', expected: 'R'),
  Decided(now: 41000000, operation: 'hit', rule: c, key: 'c:z', expected: 'A6'),
  Decided(now: 41000037, operation: 'hit', rule: c, key: 'c:z', expected: 'A5'),
  Decided(now: 41000074, operation: 'hit', rule: c, key: 'c:z', expected: 'A4'),
  Decided(now: 41000111, operation: 'hit', rule: c, key: 'c:z', expected: 'A3'),
  Decided(now: 41000148, operation: 'hit', rule: c, key: 'c:z', expected: 'A2'),
  Decided(now: 41000185, operation: 'hit', rule: c, key: 'c:z', expected: 'A1'),
  Decided(now: 41000222, operation: 'hit', rule: c, key: 'c:z', expected: 'A0'),
  Decided(now: 41000259, operation: 'hit', rule: c, key: 'c:z', expected: 'L3000'),
  Decided(now: 41000296, operation: 'hit', rule: c, key: 'c:z', expected: 'L2963'),
  Decided(now: 41000333, operation: 'hit', rule: c, key: 'c:z', expected: 'L2926'),
  Decided(now: 41000370, operation: 'hit', rule: c, key: 'c:z', expected: 'L2889'),
  Decided(now: 41000407, operation: 'hit', rule: c, key: 'c:z', expected: 'L2852'),
  Decided(now: 41000500, operation: 'peek', rule: c, key: 'c:z', expected: 'L2759'),
  Decided(now: 41000600, operation: 'hit', rule: c, key: 'c:z', expected: 'L2659'),
  Decided(now: 41143457, operation: 'hit', rule: c, key: 'c:z', expected: 'A6'),
  Decided(now: 41286314, operation: 'hit', rule: c, key: 'c:z', expected: 'A6'),
  Decided(now: 41429171, operation: 'hit', rule: c, key: 'c:z', expected: 'A6'),
  Decided(now: 41572028, operation: 'hit', rule: c, key: 'c:z', expected: 'A6'),
  Decided(now: 41714885, operation: 'hit', rule: c, key: 'c:z', expected: 'A6'),
  Decided(now: 41857742, operation: 'hit', rule: c, key: 'c:z', expected: 'A6'),
  Decided(now: 42000599, operation: 'hit', rule: c, key: 'c:z', expected: 'A6'),
  Decided(now: 42143456, operation: 'hit', rule: c, key: 'c:z', expected: 'A6'),
  Decided(now: 43000000, operation: 'refund', rule: c, key: 'c:z', expected: 'R'),
  Decided(now: 43000000, operation: 'peek', rule: c, key: 'c:z', expected: 'A7'),
  Decided(now: 43000001, operation: 'hit', rule: c, key: 'c:z', expected: 'A6'),
];

String written(RateVerdict verdict) => switch (verdict) {
  RateAllowed(:final remaining) => 'A$remaining',
  RateLimited(:final retryAfter) => 'L${retryAfter.inMicroseconds}',
};

void main() {
  test('decides as the local limiter of scribe decided in pure Dart', () {
    final buckets = RateBuckets(10000);
    for (final decided in decidedInDart) {
      final now = decided.now;
      final operation = decided.operation;
      final rule = decided.rule;
      final key = decided.key;
      final String answer;
      switch (operation) {
        case 'hit':
          answer = written(buckets.hit(key: key, rule: rule, nowMicros: now));
        case 'peek':
          answer = written(buckets.peek(key: key, rule: rule, nowMicros: now));
        default:
          buckets.refund(key: key, rule: rule, nowMicros: now);
          answer = 'R';
      }
      expect(answer, decided.expected, reason: '$operation of $key at $now');
    }
  });

  test('forgets the least recently counted bucket, and every one on clear', () {
    const one = RateRule(
      limit: 1,
      window: Duration(seconds: 10),
      penalty: Duration(seconds: 1),
      maxPenalty: Duration(seconds: 1),
      strikeMemory: Duration(seconds: 1),
    );
    final buckets = RateBuckets(2)
      ..hit(key: 'a', rule: one, nowMicros: 0)
      ..hit(key: 'b', rule: one, nowMicros: 0)
      ..hit(key: 'c', rule: one, nowMicros: 0);
    expect(written(buckets.peek(key: 'a', rule: one, nowMicros: 1)), 'A1');
    expect(buckets.peek(key: 'c', rule: one, nowMicros: 1), isA<RateLimited>());
    buckets.clear();
    expect(written(buckets.peek(key: 'c', rule: one, nowMicros: 1)), 'A1');
  });

  test('refuses buckets without capacity and a limit without calls', () {
    expect(
      () => RateBuckets(0),
      throwsA(
        isA<KitFailure>().having(
          (failure) => failure.kind,
          'kind',
          KitFailureKind.invalid,
        ),
      ),
    );
    const none = RateRule(
      limit: 0,
      window: Duration(seconds: 1),
      penalty: Duration(seconds: 1),
      maxPenalty: Duration(seconds: 1),
      strikeMemory: Duration(seconds: 1),
    );
    expect(() => RateBuckets(1).hit(key: 'x', rule: none, nowMicros: 0), throwsA(isA<KitFailure>()));
  });
}
