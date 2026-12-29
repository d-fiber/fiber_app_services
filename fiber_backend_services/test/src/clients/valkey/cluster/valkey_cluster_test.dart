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
import 'dart:io';

import 'package:fiber_backend_services/src/clients/valkey/connection/valkey_url.dart';
import 'package:fiber_backend_services/src/clients/valkey/pubsub/valkey_subscriber.dart';
import 'package:fiber_backend_services/src/engine/services.dart' show valkeyKeySlot, valkeySlotCount;
import 'package:test/test.dart';

import '../../../support/clients.dart';
import '../fake_valkey.dart';

const _half = valkeySlotCount ~/ 2;

final class _Node {
  final FakeValkey fake;
  final Map<String, String> values = {};

  _Node._(this.fake);

  static Future<_Node> start({
    required Object? Function() slots,
    Object? Function(List<Object?> command)? answer,
  }) async {
    late final _Node node;
    final fake = await FakeValkey.start(
      (command) => switch (command) {
        ['AUTH', ...] => 'OK',
        ['CLUSTER', 'SLOTS'] => slots(),
        _ => (answer ?? node._store)(command),
      },
    );
    node = _Node._(fake);
    addTearDown(fake.dispose);
    return node;
  }

  int get port => fake.port;

  List<List<Object?>> get data => [
    for (final command in fake.commands)
      if (command.first != 'CLUSTER' && command.first != 'AUTH') command,
  ];

  Object? _store(List<Object?> command) {
    if (command case ['SET', final String key, final String value]) {
      values[key] = value;
      return 'OK';
    }
    return switch (command) {
      ['GET', final String key] => values[key],
      ['ASKING'] || ['PING'] => 'OK',
      _ => const FakeError('ERR unknown command'),
    };
  }
}

List<Object?> _range({required int start, required int end, required int port}) => [
  start,
  end,
  ['127.0.0.1', port, 'node-$port'],
];

Object? Function(List<Object?> command) _movedUnlessOwned({
  required _Node Function() self,
  required bool Function(int slot) owns,
  required int Function() elsewhere,
}) => (command) {
  if (command case [_, final String key, ...]) {
    final slot = valkeyKeySlot(key);
    if (!owns(slot)) return FakeError('MOVED $slot 127.0.0.1:${elsewhere()}');
  }
  return self()._store(command);
};

Future<ValkeyClient> _cluster({required List<int> ports, String extra = ''}) async {
  final cluster = await ValkeyClient.initialize(
    ValkeyUrl.parse(
      raw:
          'valkey+cluster://:secret@'
          '${ports.map((port) => '127.0.0.1:$port').join(',')}?pool=1$extra',
    ),
  );
  addTearDown(cluster.dispose);
  return cluster;
}

Future<void> _until(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw StateError('the condition never held');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() => group('ValkeyClient of a +cluster address', () {
  late _Node low;
  late _Node high;

  setUp(() async {
    List<Object?> slots() => [
      _range(start: 0, end: _half - 1, port: low.port),
      _range(start: _half, end: valkeySlotCount - 1, port: high.port),
    ];
    low = await _Node.start(slots: slots);
    high = await _Node.start(slots: slots);
  });

  test('sends each command to the node that owns its slot', () async {
    final cluster = await _cluster(ports: [low.port]);

    await cluster.command(['SET', 'bar', 'low']);
    await cluster.command(['SET', 'foo', 'high']);

    expect(low.values, {'bar': 'low'});
    expect(high.values, {'foo': 'high'});
    expect(await cluster.command(['GET', 'foo']), 'high');
  });

  test(
    'splits a pipeline by node and answers in the order of the list',
    () async {
      final cluster = await _cluster(ports: [low.port]);

      final replies = await cluster.pipeline([
        ['SET', 'bar', '1'],
        ['SET', 'foo', '2'],
        ['GET', 'bar'],
        ['GET', 'foo'],
      ]);

      expect(replies, ['OK', 'OK', '1', '2']);
      expect(low.data, [
        ['SET', 'bar', '1'],
        ['GET', 'bar'],
      ]);
    },
  );

  test('refuses keys that hash apart without sending anything', () async {
    final cluster = await _cluster(ports: [low.port]);

    await expectLater(
      cluster.command(['MGET', 'foo', 'bar']),
      throwsA(isA<ValkeyCommandFailure>()),
    );
    expect(low.fake.commands, isEmpty);
  });

  test('follows MOVED, then sends straight to the new owner', () async {
    var isSplit = false;
    late _Node old;
    late _Node fresh;
    List<Object?> slots() => isSplit
        ? [
            _range(start: 0, end: _half - 1, port: old.port),
            _range(start: _half, end: valkeySlotCount - 1, port: fresh.port),
          ]
        : [_range(start: 0, end: valkeySlotCount - 1, port: old.port)];
    fresh = await _Node.start(slots: slots);
    old = await _Node.start(
      slots: slots,
      answer: _movedUnlessOwned(
        self: () => old,
        owns: (slot) => slot < _half,
        elsewhere: () => fresh.port,
      ),
    );
    final cluster = await _cluster(ports: [old.port]);
    await cluster.command(['PING']);
    isSplit = true;

    await cluster.command(['SET', 'foo', 'moved']);
    await _until(
      () => old.fake.commands.where((c) => c.first == 'CLUSTER').length == 2,
    );
    await cluster.command(['GET', 'foo']);

    expect(fresh.values, {'foo': 'moved'});
    expect(old.data, [
      ['PING'],
      ['SET', 'foo', 'moved'],
    ]);
  });

  test('sends a command that got ASK after ASKING, once', () async {
    late _Node source;
    late _Node target;
    List<Object?> slots() => [_range(start: 0, end: valkeySlotCount - 1, port: source.port)];
    target = await _Node.start(slots: slots);
    source = await _Node.start(
      slots: slots,
      answer: (command) => switch (command) {
        ['GET', 'foo'] => FakeError(
          'ASK ${valkeyKeySlot('foo')} 127.0.0.1:${target.port}',
        ),
        _ => source._store(command),
      },
    );
    target.values['foo'] = 'migrating';
    final cluster = await _cluster(ports: [source.port]);

    expect(await cluster.command(['GET', 'foo']), 'migrating');
    expect(await cluster.command(['GET', 'foo']), 'migrating');

    expect(target.data, [
      ['ASKING'],
      ['GET', 'foo'],
      ['ASKING'],
      ['GET', 'foo'],
    ]);
    expect(source.data, [
      ['GET', 'foo'],
      ['GET', 'foo'],
    ]);
  });

  test('gives up after a chain of redirections', () async {
    late _Node ping;
    late _Node pong;
    List<Object?> slots() => [_range(start: 0, end: valkeySlotCount - 1, port: ping.port)];
    pong = await _Node.start(
      slots: slots,
      answer: (_) => FakeError('MOVED 1 127.0.0.1:${ping.port}'),
    );
    ping = await _Node.start(
      slots: slots,
      answer: (_) => FakeError('MOVED 1 127.0.0.1:${pong.port}'),
    );
    final cluster = await _cluster(ports: [ping.port]);

    await expectLater(
      cluster.command(['GET', 'foo']),
      throwsA(
        isA<ValkeyCommandFailure>().having(
          (error) => error.message,
          'message',
          startsWith('MOVED'),
        ),
      ),
    );
    expect(
      ping.data.length + pong.data.length,
      ValkeyClient.maxRedirects + 1,
    );
  });

  test('leaves a range a map gives to a node outside unowned', () async {
    final announcer = await _Node.start(
      slots: () => [
        [
          0,
          valkeySlotCount - 1,
          ['203.0.113.7', 6379, 'outside'],
        ],
      ],
    );
    announcer.values['foo'] = 'kept';
    final cluster = await _cluster(ports: [announcer.port]);

    expect(
      await cluster.command(['GET', 'foo']),
      'kept',
      reason: 'the command left for the node the map named outside',
    );
    expect(announcer.data, [
      ['GET', 'foo'],
    ]);
  });

  for (final kind in ['MOVED', 'ASK']) {
    test('follows no $kind to a node outside the network', () async {
      late _Node liar;
      liar = await _Node.start(
        slots: () => [_range(start: 0, end: valkeySlotCount - 1, port: liar.port)],
        answer: (_) => FakeError('$kind 1 203.0.113.7:6379'),
      );
      final cluster = await _cluster(ports: [liar.port]);

      await expectLater(
        cluster.command(['GET', 'foo']),
        throwsA(
          isA<ValkeyUnavailable>().having(
            (error) => error.message,
            'message',
            contains('redirected to 203.0.113.7:6379'),
          ),
        ),
      );
    });
  }

  test('fails with the reason when no node answers the map', () async {
    final down = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = down.port;
    await down.close();
    final cluster = await _cluster(ports: [port], extra: '&connect_timeout_ms=200');

    await expectLater(
      cluster.command(['PING']),
      throwsA(isA<ValkeyUnavailable>()),
    );
  });

  test('subscribes on the first node of the address that answers', () async {
    final valkey = Uri.parse(Platform.environment['VALKEY_TEST_URL']!);
    final down = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = down.port;
    await down.close();
    final received = Completer<String>();
    final subscriber = ValkeySubscriber(
      url: ValkeyUrl.parse(
        raw:
            'valkey+cluster://${valkey.userInfo}@127.0.0.1:$port,'
            '${valkey.host}:${valkey.port}',
      ),
      pattern: 'scribe-test:cluster:*',
      onMessage: (_, payload) => received.complete(payload),
    );
    addTearDown(subscriber.close);
    await subscriber.ready;
    final publisher = await ValkeyClient.initialize(ValkeyUrl.parse(raw: valkey.toString()));
    addTearDown(publisher.dispose);

    await publisher.command(['PUBLISH', 'scribe-test:cluster:news', 'hi']);

    expect(await received.future.timeout(const Duration(seconds: 5)), 'hi');
  });
});
