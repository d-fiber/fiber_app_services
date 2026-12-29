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
import 'package:fiber_backend_services/src/clients/valkey/connection/valkey_url.dart';
import 'package:fiber_backend_services/testing.dart';

import '../../support/clients.dart';
import '../support/environment.dart';

void main() async {
  brokerConformity(
    description: 'ValkeyBroker',
    create: () => ValkeyBroker.initialize(url: ValkeyUrl.parse(raw: valkeyTestUrl())),
    visibility: const Duration(milliseconds: 300),
  );

  group('an entry it cannot deliver', () {
    late ValkeyBroker broker;
    late ValkeyClient client;
    late String queue;
    const visibility = Duration(milliseconds: 20);

    setUp(() async {
      broker = await ValkeyBroker.initialize(url: ValkeyUrl.parse(raw: valkeyTestUrl()));
      client = await ValkeyClient.initialize(ValkeyUrl.parse(raw: valkeyTestUrl()));
      queue = 'bodiless-${Identifier.next()}';
      await broker.declare(queue);
    });
    tearDown(() async {
      await client.command(['DEL', 'q:$queue']);
      await client.dispose();
      await broker.dispose();
    });

    Future<List<ReceivedMessage>> receiveAfterVisibility() async {
      await Future<void>.delayed(visibility * 3);
      return broker.receive(
        queue: queue,
        max: 10,
        visibility: visibility,
        wait: Duration.zero,
      );
    }

    Future<Object?> pendingCount() async =>
        ((await client.command(['XPENDING', 'q:$queue', ValkeyBroker.group]))! as List<Object?>)[0];

    test('leaves nothing pending when deleted while pending', () async {
      await broker.publish(queue: queue, body: 'job');
      final [message] = await receiveAfterVisibility();
      await client.command(['XDEL', 'q:$queue', message.receipt]);
      expect(await receiveAfterVisibility(), isEmpty);
      expect(await pendingCount(), 0, reason: 'a deleted entry stays pending');
    });

    test('is acknowledged and dropped when it has no body', () async {
      await client.command(['XADD', 'q:$queue', '*', 'other', 'value']);
      expect(await receiveAfterVisibility(), isEmpty);
      expect(await receiveAfterVisibility(), isEmpty);
      expect(
        await pendingCount(),
        0,
        reason: 'an entry without a body stays pending and is claimed again',
      );
      expect(
        await client.command(['XLEN', 'q:$queue']),
        0,
        reason: 'an entry without a body stays in the stream',
      );
    });
  });

  test('creates its group again when Valkey lost it, and goes on', () async {
    final url = ValkeyUrl.parse(raw: valkeyTestUrl());
    final broker = await ValkeyBroker.initialize(url: url);
    final client = await ValkeyClient.initialize(url);
    final queue = 'flushed-${Identifier.next()}';
    addTearDown(() async {
      await client.command(['DEL', 'q:$queue']);
      await client.dispose();
      await broker.dispose();
    });
    await broker.declare(queue);
    await client.command(['DEL', 'q:$queue']);
    await broker.publish(queue: queue, body: 'after the flush');
    final received = await broker.receive(
      queue: queue,
      max: 10,
      visibility: const Duration(seconds: 30),
      wait: Duration.zero,
    );
    expect(received.map((message) => message.body).toList(), ['after the flush']);
  });

  test('hands over an entry whose body is not UTF-8, which the worker '
      'buries as unreadable, and keeps reading the stream', () async {
    final url = ValkeyUrl.parse(raw: valkeyTestUrl());
    final broker = await ValkeyBroker.initialize(url: url);
    final client = await ValkeyClient.initialize(url);
    final queue = 'raw-${Identifier.next()}';
    addTearDown(() async {
      await client.command(['DEL', 'q:$queue']);
      await client.dispose();
      await broker.dispose();
    });
    await broker.declare(queue);
    await client.command([
      'XADD',
      'q:$queue',
      '*',
      'body',
      const [0x7b, 0xff, 0xfe, 0x7d],
    ]);
    await broker.publish(queue: queue, body: '{"job":"next"}');

    final messages = await broker.receive(
      queue: queue,
      max: 10,
      visibility: const Duration(seconds: 30),
      wait: Duration.zero,
    );

    expect(messages.map((message) => message.body), [
      '{\u{fffd}\u{fffd}}',
      '{"job":"next"}',
    ]);
    expect(
      () => jsonDecode(messages.first.body),
      throwsFormatException,
      reason:
          'a body the worker could decode would run instead of being '
          'buried as unreadable',
    );
  });

  test('keeps the streams of two prefixes apart', () async {
    final url = ValkeyUrl.parse(raw: valkeyTestUrl());
    final staging = await ValkeyBroker.initialize(url: url, prefix: 'staging-');
    final production = await ValkeyBroker.initialize(url: url);
    final client = await ValkeyClient.initialize(url);
    final queue = 'prefixed-${Identifier.next()}';
    addTearDown(() async {
      await client.command(['DEL', 'q:$queue', 'staging-q:$queue']);
      await client.dispose();
      await staging.dispose();
      await production.dispose();
    });
    await staging.declare(queue);
    await production.declare(queue);
    await staging.publish(queue: queue, body: 'staging job');
    expect(await client.command(['XLEN', 'staging-q:$queue']), 1);
    expect(
      await production.receive(
        queue: queue,
        max: 10,
        visibility: const Duration(seconds: 1),
        wait: Duration.zero,
      ),
      isEmpty,
      reason: 'the broker without a prefix read the stream of staging',
    );
  });

  test(
    'keeps a dead-letter stream to its cap',
    () async {
      final broker = await ValkeyBroker.initialize(url: ValkeyUrl.parse(raw: valkeyTestUrl()));
      final client = await ValkeyClient.initialize(ValkeyUrl.parse(raw: valkeyTestUrl()));
      addTearDown(() async {
        await client.command(['DEL', 'q:cap-test-dead']);
        await client.dispose();
        await broker.dispose();
      });
      await broker.declare('cap-test-dead');
      await client.command(['DEL', 'q:cap-test-dead']);
      for (var index = 0; index < ValkeyBroker.deadLetterCap + 500; index++) {
        if (index % 1000 == 0) await Future<void>.delayed(Duration.zero);
        await broker.publish(queue: 'cap-test-dead', body: 'job');
      }
      final length = await client.command(['XLEN', 'q:cap-test-dead']);
      expect(
        length,
        isA<int>().having(
          (l) => l,
          'length',
          lessThan(ValkeyBroker.deadLetterCap + 500),
        ),
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
