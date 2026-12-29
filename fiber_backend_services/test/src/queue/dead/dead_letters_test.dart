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

import 'package:fiber_backend_services/fiber_backend_services.dart';
import 'package:fiber_backend_services/src/clients/valkey/connection/valkey_url.dart';
import 'package:fiber_backend_services/src/queue/addressing/queue_keys.dart';
import 'package:fiber_backend_services/src/queue/job/envelope.dart';
import 'package:fiber_backend_services/testing.dart';

import '../../support/clients.dart';
import '../support/environment.dart';
import '../support/jobs.dart';

const QueueKeys _keys = QueueKeys('');

String _dead({required String id, required String text, int attempt = 6}) =>
    Envelope(id: id, data: {'text': text}, attempt: attempt).encode();

void _deadLetterSuite({required String description, required FutureOr<Broker> Function() create}) =>
    group('$description:', () {
      late Broker broker;
      late QueueClient<Note> emails;
      late String name;

      setUp(() async {
        Models.register<Note>(Note.fromJson);
        await Valkey.initialize(valkeyTestUrl());
        broker = await create();
        name = 'emails-${Identifier.next().substring(20).toLowerCase()}';
        emails = textQueue(name: name, handle: (_) async {});
        await QueueCapability.initializeWith(broker: broker, queues: [emails]);
      });
      tearDown(() async {
        await QueueCapability.reset();
        await Valkey.client.command(['DEL', _keys.delayed]);
        await Valkey.dispose();
      });

      Future<List<String>> waiting(String queue) async {
        final messages = await broker.receive(
          queue: queue,
          max: 10,
          visibility: const Duration(seconds: 30),
          wait: Duration.zero,
        );
        return messages.map((message) => message.body).toList();
      }

      test(
        'hands out a dead job read as its model, and retries it from the first attempt',
        () async {
          await broker.publish(
            queue: emails.deadLetterName,
            body: _dead(id: 'job-1', text: 'welcome'),
          );
          final dead = (await emails.deadLetters.take()).single;
          expect(dead.id, 'job-1');
          expect(dead.data?.text, 'welcome');
          expect(dead.attempt, 6);
          await dead.retry();
          final again = Envelope.decode((await waiting(name)).single);
          expect(again.id, 'job-1');
          expect(again.attempt, 1);
          expect(await emails.deadLetters.take(), isEmpty);
        },
      );

      test('drops a discarded job for good', () async {
        await broker.publish(
          queue: emails.deadLetterName,
          body: _dead(id: 'job-2', text: 'old'),
        );
        await (await emails.deadLetters.take()).single.discard();
        expect(await emails.deadLetters.all.retry(), 0);
        expect(await waiting(name), isEmpty);
      });

      test('hands a job left alone out again once its hold runs out', () async {
        await broker.publish(
          queue: emails.deadLetterName,
          body: _dead(id: 'job-3', text: 'later'),
        );
        const hold = Duration(milliseconds: 300);
        expect(await emails.deadLetters.take(hold: hold), hasLength(1));
        expect(await emails.deadLetters.take(hold: hold), isEmpty);
        await Future<void>.delayed(hold * 2);
        expect(await emails.deadLetters.take(hold: hold), hasLength(1));
      });

      test('retries every readable job, and leaves one it cannot read', () async {
        for (var index = 0; index < 12; index++) {
          await broker.publish(
            queue: emails.deadLetterName,
            body: _dead(id: 'job-$index', text: 'n'),
          );
        }
        await broker.publish(queue: emails.deadLetterName, body: 'not an envelope');
        expect(await emails.deadLetters.all.retry(), 12);
        expect(await waiting(name), hasLength(10));
        expect(await emails.deadLetters.count(), 1);
      });

      test('refuses to retry a job it cannot read, and purges it', () async {
        await broker.publish(queue: emails.deadLetterName, body: 'not an envelope');
        final dead = (await emails.deadLetters.take()).single;
        expect(dead.id, null);
        expect(dead.data, null);
        expect(dead.body, 'not an envelope');
        expect(dead.retry, throwsStateError);
      });

      test('purges every dead job', () async {
        for (var index = 0; index < 3; index++) {
          await broker.publish(
            queue: emails.deadLetterName,
            body: _dead(id: 'job-$index', text: 'n'),
          );
        }
        expect(await emails.deadLetters.purge(), 3);
        expect(await emails.deadLetters.take(), isEmpty);
      });

      test('refuses to take more than SQS hands out at once', () {
        expect(() => emails.deadLetters.take(max: 11), throwsArgumentError);
        expect(() => emails.deadLetters.take(max: 0), throwsArgumentError);
      });
    });

base class _DyingAtOnceBroker implements Broker {
  final MemoryBroker inner;

  _DyingAtOnceBroker(this.inner);

  @override
  Future<void> publish({required String queue, required String body}) => inner.publish(
    queue: queue.endsWith(QueueClient.deadSuffix) ? queue : '$queue${QueueClient.deadSuffix}',
    body: body,
  );

  @override
  Future<void> declare(String queue) => inner.declare(queue);

  @override
  Future<List<ReceivedMessage>> receive({
    required String queue,
    required int max,
    required Duration visibility,
    required Duration wait,
  }) => inner.receive(queue: queue, max: max, visibility: visibility, wait: wait);

  @override
  Future<void> extend({
    required String queue,
    required ReceivedMessage message,
    required Duration visibility,
  }) => inner.extend(queue: queue, message: message, visibility: visibility);

  @override
  Future<void> acknowledge({required String queue, required ReceivedMessage message}) =>
      inner.acknowledge(queue: queue, message: message);

  @override
  Future<int?> waiting(String queue) => inner.waiting(queue);

  @override
  Future<void> dispose() async => inner.dispose();
}

/// A broker whose retried jobs die again at once, which hides nothing it
/// hands out, and which receives [late] in the dead-letter queue right
/// after the first job dies again: a call then meets a job it already
/// took before a new one, in one batch.
final class _LateJobBroker extends _DyingAtOnceBroker {
  final String late;

  /// The bodies of the jobs retried, in order.
  final List<String> retried = [];
  bool _isLateSent = false;

  _LateJobBroker(super.inner, this.late);

  @override
  Future<void> publish({required String queue, required String body}) async {
    if (!queue.endsWith(QueueClient.deadSuffix)) retried.add(body);
    await super.publish(queue: queue, body: body);
    if (_isLateSent || queue.endsWith(QueueClient.deadSuffix)) return;
    _isLateSent = true;
    await inner.publish(queue: '$queue${QueueClient.deadSuffix}', body: late);
  }

  @override
  Future<List<ReceivedMessage>> receive({
    required String queue,
    required int max,
    required Duration visibility,
    required Duration wait,
  }) => inner.receive(queue: queue, max: max, visibility: Duration.zero, wait: wait);
}

void main() async {
  _deadLetterSuite(description: 'MemoryBroker', create: MemoryBroker.new);

  test('leaves a new job met after one already taken to the next call, which retries it', () async {
    // Arrange
    Models.register<Note>(Note.fromJson);
    await Valkey.initialize(valkeyTestUrl());
    addTearDown(() async {
      await QueueCapability.reset();
      await Valkey.dispose();
    });
    final late = _dead(id: 'job-3', text: 'late');
    final broker = _LateJobBroker(MemoryBroker(), late);
    final emails = textQueue(name: 'emails-late', handle: (_) async {});
    await QueueCapability.initializeWith(broker: broker, queues: [emails]);
    await broker.publish(
      queue: emails.deadLetterName,
      body: _dead(id: 'job-1', text: 'welcome'),
    );

    // Act
    final first = await emails.deadLetters.all.retry();
    final afterFirst = [...broker.retried];
    final second = await emails.deadLetters.all.retry();

    // Assert
    expect(first, 1);
    expect(afterFirst, [contains('"job-1"')]);
    expect(second, 2);
    expect(broker.retried.skip(1), [contains('"job-1"'), contains('"job-3"')]);
  });

  test('retries a job that dies again at once only once per call', () async {
    Models.register<Note>(Note.fromJson);
    await Valkey.initialize(valkeyTestUrl());
    addTearDown(() async {
      await QueueCapability.reset();
      await Valkey.dispose();
    });
    final broker = _DyingAtOnceBroker(MemoryBroker());
    final emails = textQueue(name: 'emails-bouncing', handle: (_) async {});
    await QueueCapability.initializeWith(broker: broker, queues: [emails]);
    await broker.publish(
      queue: emails.deadLetterName,
      body: _dead(id: 'job-1', text: 'welcome'),
    );
    final retried = await emails.deadLetters.all.retry().timeout(
      const Duration(seconds: 5),
      onTimeout: () => -1,
    );
    expect(retried, 1, reason: 'all.retry went round the same job for ever');
  });
  _deadLetterSuite(
    description: 'ValkeyBroker',
    create: () => ValkeyBroker.initialize(url: ValkeyUrl.parse(raw: valkeyTestUrl())),
  );
}
