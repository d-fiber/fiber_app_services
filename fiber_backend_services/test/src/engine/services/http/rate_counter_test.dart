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
import 'package:fiber_backend_services/src/engine/services.dart';
import 'package:test/test.dart';

import '../../support/valkey.dart';

CountedRule _rule({int limit = 2, bool isFailOpen = true, Duration window = const Duration(minutes: 1)}) => CountedRule(
  key: 'test',
  limit: limit,
  window: window,
  penalty: const Duration(seconds: 3),
  maxPenalty: const Duration(minutes: 1),
  strikeMemory: const Duration(hours: 1),
  isFailOpen: isFailOpen,
);

void main() {
  test('counts in memory, blocks past the limit and gives a call back', () async {
    // Arrange
    final counter = RateCounter.local();
    final rule = _rule();

    // Act
    final first = await counter.hit(rule: rule, bucket: 'bucket');
    await counter.hit(rule: rule, bucket: 'bucket');
    final peeked = await counter.peek(rule: rule, bucket: 'bucket');
    await counter.refund(rule: rule, bucket: 'bucket');
    final again = await counter.hit(rule: rule, bucket: 'bucket');

    // Assert
    expect(first, isA<RateCountAllowed>().having((count) => count.remaining, 'remaining', 1));
    expect(peeked, isA<RateCountLimited>());
    expect(again, isA<RateCountAllowed>());
    expect(counter.counts, isEmpty);
  });

  test('counts each call plainly and reads the counts back', () async {
    // Arrange
    final counter = RateCounter.memory();
    final rule = _rule(limit: 1);

    // Act
    await counter.hit(rule: rule, bucket: 'a');
    final over = await counter.hit(rule: rule, bucket: 'a');
    await counter.hit(rule: rule, bucket: 'b');
    final counts = counter.counts;
    counter.clear();

    // Assert
    expect(over, isA<RateCountLimited>().having((count) => count.wait, 'wait', const Duration(seconds: 3)));
    expect(counts, {'test:a': 2, 'test:b': 1});
    expect(counter.counts, isEmpty);
  });

  test('refuses a rule that cannot count and a bucket too long for Valkey', () async {
    // Arrange
    final counter = RateCounter.valkey(client: await live());
    final short = _rule(window: Duration.zero);

    // Act
    final refusal = short.refusal;

    // Assert
    expect(refusal?.name, 'limit');
    expect(_rule().refusal, isNull);
    await expectLater(counter.hit(rule: short, bucket: 'bucket'), throwsArgumentError);
    await expectLater(counter.peek(rule: _rule(), bucket: 'x' * 201), throwsArgumentError);
  });

  test('counts on Valkey and remembers the block it answered', () async {
    // Arrange
    final client = await live();
    final counter = RateCounter.valkey(client: client);
    final bucket = 'bucket-${DateTime.now().microsecondsSinceEpoch}';
    final rule = _rule(limit: 1);

    // Act
    final first = await counter.hit(rule: rule, bucket: bucket);
    final second = await counter.hit(rule: rule, bucket: bucket);
    final third = await counter.peek(rule: rule, bucket: bucket);

    // Assert
    expect(first, isA<RateCountAllowed>());
    expect(second, isA<RateCountLimited>().having((count) => count.wait, 'wait', const Duration(seconds: 3)));
    expect(third, isA<RateCountLimited>());
    await client.command(['DEL', '${client.url.prefix}rl:test:$bucket']);
  });

  test('reports an outage of Valkey once, then counts in memory or refuses', () async {
    // Arrange
    final events = <RateEvent>[];
    final client = await ValkeyClient.initialize(ValkeyUrl.parse(raw: 'valkey://127.0.0.1:1?connect_timeout_ms=200'));
    addTearDown(client.dispose);
    final counter = RateCounter.valkey(client: client, onEvent: events.add);

    // Act
    final open = await counter.hit(rule: _rule(), bucket: 'bucket');
    final closed = await counter.hit(rule: _rule(isFailOpen: false), bucket: 'bucket');

    // Assert
    expect(open, isA<RateCountAllowed>());
    expect(closed, isA<RateCountUnavailable>().having((count) => count.wait, 'wait', const Duration(seconds: 3)));
    expect(events, [isA<RateOutage>()]);
  });
}
