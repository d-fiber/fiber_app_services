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
import 'package:fiber_backend_services/src/queue/addressing/queue_keys.dart';
import 'package:fiber_backend_services/src/queue/job/envelope.dart';
import 'package:fiber_backend_services/src/queue/sending/delayed/delayed_jobs.dart';
import 'package:fiber_backend_services/src/queue/sending/delayed/valkey_delayed_jobs.dart';
import 'package:fiber_backend_services/src/queue/sending/departure.dart';
import 'package:fiber_backend_services/src/queue/sending/gate/job_gate.dart';
import 'package:fiber_backend_services/src/queue/sending/outgoing_job.dart';
import 'package:fiber_backend_services/testing.dart';

import '../../../support/clients.dart';
import '../../support/environment.dart';

const QueueKeys _keys = QueueKeys('');

/// Parks [body] for [queue] for [quiet] in place of the job of [key], the
/// way a debounced push outside a transaction does, through the engine.
Future<void> _debounce({
  required DelayedJobs delayed,
  required String queue,
  required String key,
  required String body,
  required Duration quiet,
}) async {
  final departure = Departure(broker: MemoryBroker(), delayed: delayed, keys: _keys);
  await departure.send(
    queue: queue,
    jobs: [
      OutgoingJob(
        id: Envelope.decode(body).id,
        body: body,
        gate: DebounceGate(key: key, span: quiet),
      ),
    ],
    delay: Duration.zero,
  );
}

final class _FailingBroker implements Broker {
  @override
  Future<void> publish({required String queue, required String body}) async =>
      throw const FormatException('broker down');

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

String _job(String id) => Envelope(id: id, data: const {}, attempt: 1).encode();

void main() {
  late ValkeyClient valkey;
  late MemoryBroker broker;
  late ValkeyDelayedJobs delayed;
  late String queue;

  setUp(() async {
    valkey = await ValkeyClient.initialize(ValkeyUrl.parse(raw: valkeyTestUrl()));
    await valkey.command(['DEL', _keys.delayed, _keys.delayedIds]);
    broker = MemoryBroker();
    queue = 'delayed-${Identifier.next().substring(24)}';
    await broker.declare(queue);
    delayed = await ValkeyDelayedJobs.initialize(valkey: valkey, broker: broker, keys: _keys);
  });
  tearDown(() async {
    await valkey.command(['DEL', _keys.delayed, _keys.delayedIds]);
    await valkey.dispose();
  });

  test('publishes a job once it is due, not before', () async {
    await delayed.park(queue: queue, body: _job('later'), delay: const Duration(milliseconds: 300));
    expect(await delayed.promote(), 0);
    expect(broker.bodies(queue), isEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 350));
    expect(await delayed.promote(), 1);
    expect(broker.bodies(queue), [_job('later')]);
    expect(await valkey.command(['ZCARD', _keys.delayed]), 0);
  });

  test(
    'publishes a due job once when two instances promote together',
    () async {
      final other = await ValkeyDelayedJobs.initialize(valkey: valkey, broker: broker, keys: _keys);
      await delayed.park(queue: queue, body: _job('once'), delay: Duration.zero);
      await Future.wait([delayed.promote(), other.promote()]);
      expect(broker.bodies(queue), [_job('once')]);
    },
  );

  test('keeps a job it failed to publish, for after the lease', () async {
    final failing = await ValkeyDelayedJobs.initialize(valkey: valkey, broker: _FailingBroker(), keys: _keys);
    await failing.park(queue: queue, body: _job('kept'), delay: Duration.zero);
    expect(await failing.promote(), 0);
    expect(await valkey.command(['ZCARD', _keys.delayed]), 1);
    expect(await delayed.promote(), 0, reason: 'the lease hides it');
  });

  test('removes a member it cannot read instead of meeting it again', () async {
    await valkey.command(['ZADD', _keys.delayed, 0, 'not json']);
    await delayed.park(queue: queue, body: _job('fine'), delay: Duration.zero);
    expect(await delayed.promote(), 1);
    expect(await valkey.command(['ZCARD', _keys.delayed]), 0);
    expect(broker.bodies(queue), [_job('fine')]);
  });

  test('forgets the identifier of a member it cannot read', () async {
    final member = jsonEncode({
      'queue': queue,
      'body': jsonEncode({
        'id': 'broken',
        'attempt': 0,
        'data': <String, Object?>{},
      }),
    });
    await valkey.command(['ZADD', _keys.delayed, 0, member]);
    await valkey.command(['HSET', _keys.delayedIds, 'broken', member]);
    expect(await delayed.promote(), 0);
    expect(await valkey.command(['ZCARD', _keys.delayed]), 0);
    expect(
      await valkey.command(['HLEN', _keys.delayedIds]),
      0,
      reason: 'the index still names a member that was removed',
    );
  });

  test('logs one line per turn for the members it could not publish', () async {
    final log = LogRecorder();
    Logger.configure(sink: log.call);
    addTearDown(Logger.reset);
    final failing = await ValkeyDelayedJobs.initialize(valkey: valkey, broker: _FailingBroker(), keys: _keys);
    for (var index = 0; index < 3; index++) {
      await valkey.command(['ZADD', _keys.delayed, 0, 'not json $index']);
      await failing.park(queue: queue, body: _job('kept $index'), delay: Duration.zero);
    }
    expect(await failing.promote(), 0);
    final warnings = [
      for (final entry in log.entries)
        if (entry['severity'] == 'WARNING') entry,
    ];
    expect(warnings, hasLength(2), reason: 'one line per member floods');
    expect(warnings.map((entry) => entry['count']).toList(), [3, 3]);
  });

  test(
    'writes the queue in the member, so any instance can publish it',
    () async {
      await delayed.park(queue: queue, body: _job('body'), delay: const Duration(hours: 1));
      final members = await valkey.command(['ZRANGE', _keys.delayed, 0, -1]);
      expect(members, [
        jsonEncode({'queue': queue, 'body': _job('body')}),
      ]);
    },
  );

  test('cancels a parked job by its identifier, once', () async {
    await delayed.park(queue: queue, body: _job('reminder'), delay: const Duration(hours: 1));
    await delayed.park(queue: queue, body: _job('other'), delay: const Duration(hours: 1));
    expect(await delayed.cancel('reminder'), isTrue);
    expect(await delayed.cancel('reminder'), isFalse);
    expect(await delayed.cancel('never parked'), isFalse);
    expect(await valkey.command(['ZCARD', _keys.delayed]), 1);
    expect(await valkey.command(['HLEN', _keys.delayedIds]), 1);
  });

  test('forgets the identifier of a job once it is published', () async {
    await delayed.park(queue: queue, body: _job('due'), delay: Duration.zero);
    expect(await delayed.promote(), 1);
    expect(await valkey.command(['HLEN', _keys.delayedIds]), 0);
    expect(await delayed.cancel('due'), isFalse);
  });

  test('cancels the retry a failed job waits for', () async {
    const first = Envelope(id: 'retried', data: {}, attempt: 1);
    await delayed.park(queue: queue, body: first.encode(), delay: Duration.zero);
    await delayed.promote();
    await delayed.park(queue: queue, body: first.at(2).encode(), delay: const Duration(hours: 1));
    expect(await delayed.cancel('retried'), isTrue);
    expect(await valkey.command(['ZCARD', _keys.delayed]), 0);
  });

  test(
    'cancels the job a debounce replaced, never the one that replaced it',
    () async {
      await _debounce(
        delayed: delayed,
        queue: queue,
        key: 'doc',
        body: _job('first'),
        quiet: const Duration(hours: 1),
      );
      await _debounce(
        delayed: delayed,
        queue: queue,
        key: 'doc',
        body: _job('second'),
        quiet: const Duration(hours: 1),
      );
      expect(await delayed.cancel('first'), isFalse);
      expect(await valkey.command(['ZCARD', _keys.delayed]), 1);
      expect(await delayed.cancel('second'), isTrue);
      await valkey.command(['DEL', _keys.debounce(queue: queue, key: 'doc')]);
    },
  );
}
