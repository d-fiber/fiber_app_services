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

import '../../../support/valkey.dart';

void main() {
  test('names the keys of the queues under a prefix', () {
    const keys = ValkeyQueueKeys('staging-');
    expect(keys.delayed, 'staging-q:delayed');
    expect(keys.delayedIds, '{staging-q:delayed}:ids');
    expect(keys.debounce(queue: 'mail', key: 'k'), '{staging-q:delayed}:debounce:mail:k');
    expect(keys.unique(queue: 'mail', key: 'u'), 'staging-q:unique:mail:u');
    expect(keys.stream('mail'), 'staging-q:mail');
  });

  test('parks, claims, cancels and removes jobs of the delayed set', () async {
    final client = await live();
    final keys = ValkeyQueueKeys(
      'engine-test-${DateTime.now().microsecondsSinceEpoch}:',
    );
    final delayed = ValkeyDelayedSet(client: client, keys: keys);
    await delayed.park(queue: 'mail', body: '{"id":"j1"}', id: 'j1', delay: Duration.zero);
    await delayed.park(
      queue: 'mail',
      body: '{"id":"j2"}',
      id: 'j2',
      delay: const Duration(hours: 1),
    );
    final due = await delayed.claim(
      turn: 10,
      lease: const Duration(seconds: 30),
    );
    expect(due, [r'{"queue":"mail","body":"{\"id\":\"j1\"}"}']);
    expect(await delayed.cancel('j2'), isTrue);
    expect(await delayed.cancel('j2'), isFalse);
    await delayed.remove([DelayedDone(member: due.single, id: 'j1')]);
    expect(await client.command(['ZCARD', keys.delayed]), 0);
    expect(await client.command(['HLEN', keys.delayedIds]), 0);
  });

  test(
    'publishes, receives and acknowledges through the Valkey broker',
    () async {
      final client = await live();
      final prefix = 'engine-test-${DateTime.now().microsecondsSinceEpoch}:';
      final broker = await ValkeyBrokerHandle.initialize(
        url: ValkeyUrl.parse(raw: valkeyTestUrl),
        prefix: prefix,
        consumer: 'host-1',
      );
      addTearDown(broker.dispose);
      await broker.declare('mail');
      await broker.publish(queue: 'mail', body: '{"id":"j1"}');

      final receipt = await broker.receive(
        queue: 'mail',
        max: 10,
        visibility: const Duration(seconds: 30),
        wait: Duration.zero,
      );
      final message = receipt.messages.single;
      await broker.acknowledge(queue: 'mail', receipt: message.receipt);

      expect(message.body, '{"id":"j1"}');
      expect(message.redeliveries, 0);
      expect(receipt.isRegrouped, isFalse);
      expect(receipt.dropped, 0);
      expect(await broker.waiting('mail'), 0);
      expect(await client.command(['XLEN', '${prefix}q:mail']), 0);
    },
  );
}
