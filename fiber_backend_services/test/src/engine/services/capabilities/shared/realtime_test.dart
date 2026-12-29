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

import 'dart:async';

import 'package:fiber_backend_services/src/engine/services.dart';
import 'package:test/test.dart';

import '../../../support/valkey.dart';

void main() {
  test('keeps, publishes and replays the events of a family', () async {
    final realtime = ValkeyRealtime(await live());
    final family = 'engine-test-${DateTime.now().microsecondsSinceEpoch}';
    final heard = <ValkeyRealtimeHeard>[];
    final both = Completer<void>();
    final subscriber = ValkeySubscriber(
      url: realtime.client.url,
      pattern: realtime.pattern,
      onMessage:
          (
            channel,
            payload,
          ) {
            final message = realtime.read(channel, payload);
            if (message != null && message.topic.startsWith(family)) heard.add(message);
            if (heard.length == 2) both.complete();
          },
    );
    addTearDown(subscriber.close);
    await subscriber.ready;

    final first = await realtime.publishKept(
      topic: '$family:1',
      payload: '"a"',
      family: family,
      keep: 10,
    );
    await realtime.publish(topic: '$family:2', payload: '"b"');
    await both.future.timeout(const Duration(seconds: 5));
    final firstTwo = [...heard];
    final second = await realtime.publishKept(
      topic: '$family:1',
      payload: '"c"',
      family: family,
      keep: 10,
    );
    final replay = await realtime.keptAfter(family: family, after: first, limit: 5);
    await realtime.markGap(family: family, keep: 10);
    final afterGap = await realtime.keptAfter(family: family, after: first, limit: 5);
    await realtime.client.command([
      'DEL',
      realtime.pattern.replaceFirst('*', 'kept:$family'),
    ]);

    expect(
      firstTwo.map((message) => '${message.topic} ${message.payload} ${message.id} ${message.isPresence}').toList(),
      [
        '$family:1 "a" $first false',
        '$family:2 "b" null false',
      ],
    );
    expect(replay.isComplete, isTrue);
    expect(replay.events.map((event) => '${event.id} ${event.topic} ${event.data}').toList(), [
      '$second $family:1 "c"',
    ]);
    expect(afterGap.isComplete, isFalse);
    expect(
      (await realtime.keptAfter(family: '$family-none', after: '0-0', limit: 5)).isComplete,
      isFalse,
    );
  });

  test('holds, reads and drops the presences of a topic', () async {
    final realtime = ValkeyRealtime(await live());
    final topic = 'room:${DateTime.now().microsecondsSinceEpoch}';
    await realtime.holdPresence(
      topic: topic,
      entries: {
        'r1': 'v1',
        'r2': 'v2',
      },
      keep: const Duration(seconds: 30),
    );

    expect(await realtime.presenceOn(topic), {'r1': 'v1', 'r2': 'v2'});
    expect(await realtime.dropPresence(topic: topic, ref: 'r1'), isTrue);
    expect(await realtime.dropPresence(topic: topic, ref: 'r1'), isFalse);
    expect(await realtime.presenceOn(topic), {'r2': 'v2'});
    await realtime.dropPresence(topic: topic, ref: 'r2');
  });
}
