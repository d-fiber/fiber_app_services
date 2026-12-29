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

import 'package:fiber_backend_services/src/realtime/presence.dart';
import 'package:fiber_backend_services/src/realtime/presence_board.dart';
import 'package:fiber_backend_services/src/realtime/topic.dart';
import 'package:fiber_backend_services/src/realtime/transport/memory_transport.dart';
import 'package:fiber_backend_services/src/realtime/transport/realtime_transport.dart';
import 'package:test/test.dart';

/// Turns the event loop until [condition] holds, for five seconds at
/// most: a renewal reaches the transport through the mailbox of the engine,
/// whose answers come back as port messages after a number of turns no test
/// can fix.
Future<void> _until(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!condition() && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
}

final class _HeldBack implements RealtimeTransport {
  final MemoryTransport _inner;
  Completer<void>? gate;
  final holding = <String>[];

  _HeldBack(this._inner);

  @override
  Future<void> holdPresence({
    required String topicId,
    required Map<String, String> entries,
    required Duration keep,
  }) async {
    holding.add(topicId);
    await gate?.future;
    await _inner.holdPresence(topicId: topicId, entries: entries, keep: keep);
  }

  @override
  Future<void> get ready => _inner.ready;

  @override
  Future<void> publish({required String topicId, required String payload}) =>
      _inner.publish(topicId: topicId, payload: payload);

  @override
  Future<String> publishKept({
    required String topicId,
    required String payload,
    required String family,
    required int keep,
  }) => _inner.publishKept(topicId: topicId, payload: payload, family: family, keep: keep);

  @override
  Future<KeptEvents> keptAfter({required String family, required String after, required int limit}) =>
      _inner.keptAfter(family: family, after: after, limit: limit);

  @override
  Future<void> markGap(String family, {required int keep}) => _inner.markGap(family, keep: keep);

  @override
  Future<void> publishPresence({required String topicId, required String payload}) =>
      _inner.publishPresence(topicId: topicId, payload: payload);

  @override
  Future<Map<String, String>> presenceOn(String topicId) => _inner.presenceOn(topicId);

  @override
  Future<bool> dropPresence({required String topicId, required String ref}) =>
      _inner.dropPresence(topicId: topicId, ref: ref);

  @override
  Future<void> dispose() => _inner.dispose();
}

void main() {
  late MemoryTransport transport;
  late PresenceBoard board;

  setUp(() async {
    transport = MemoryTransport(
      TransportListener(
        onMessage: (_, _, _) {},
        onPresence: (topicId, payload) => board.received(topicId: topicId, payload: payload),
        onGap: () {},
      ),
    );
    board = await PresenceBoard.initialize(transport);
    addTearDown(board.dispose);
  });

  test('removes a presence that lapsed and tells its departure once', () async {
    final lapsed = DateTime.now().subtract(const Duration(minutes: 1)).millisecondsSinceEpoch;
    await transport.holdPresence(
      topicId: 'room:1',
      entries: {
        'ghost': '{"key":"bob","state":null,"until":$lapsed}',
      },
      keep: const Duration(minutes: 1),
    );
    final changes = <PresenceChange>[];
    board.changes('room:1').listen(changes.add);

    final members = await board.join(
      presence: Presence(
        topic: Topic(name: 'room', key: '1'),
        key: 'ana',
      ),
      ref: 'ref-ana',
    );
    await board.join(
      presence: Presence(
        topic: Topic(name: 'room', key: '1'),
        key: 'cleo',
      ),
      ref: 'ref-cleo',
    );
    await pumpEventQueue();

    expect(members.keys, ['ref-ana']);
    expect(
      [
        for (final change in changes)
          if (change is PresenceLeave) change.ref,
      ],
      ['ghost'],
    );
  });

  test('drops a change of presence of another shape', () async {
    final changes = <PresenceChange>[];
    board.changes('room:1').listen(changes.add);

    board
      ..received(topicId: 'room:1', payload: '{"join":{"ref":1}}')
      ..received(topicId: 'room:1', payload: 'not json')
      ..received(topicId: 'room:1', payload: '{"leave":{"ref":"a","key":"ana"}}');
    await pumpEventQueue();

    expect(changes.single, isA<PresenceLeave>());
  });

  test('renews every topic at once, and once while a renewal runs', () async {
    final held = _HeldBack(
      MemoryTransport(
        TransportListener(
          onMessage: (_, _, _) {},
          onPresence: (_, _) {},
          onGap: () {},
        ),
      ),
    );
    final slow = await PresenceBoard.initialize(held);
    addTearDown(slow.dispose);
    for (final room in ['1', '2', '3']) {
      await slow.join(
        presence: Presence(
          topic: Topic(name: 'room', key: room),
          key: 'ana',
        ),
        ref: 'ref-$room',
      );
    }
    held
      ..holding.clear()
      ..gate = Completer();

    final first = slow.renewNow();
    final second = slow.renewNow();
    await _until(() => held.holding.length >= 3);

    expect(
      held.holding,
      unorderedEquals(['room:1', 'room:2', 'room:3']),
      reason: 'each topic waits for the one before it, or renews twice',
    );
    held.gate!.complete();
    await Future.wait([first, second]);
    expect(held.holding, hasLength(3));
  });

  test('refuses a state over 1 KiB and a key no topic holds', () {
    expect(
      () => Presence(
        topic: Topic(name: 'room', key: '1'),
        key: 'ana',
        state: 'x' * Presence.maxStateBytes,
      ),
      throwsArgumentError,
    );
    expect(
      () => Presence(
        topic: Topic(name: 'room', key: '1'),
        key: 'ana smith',
      ),
      throwsArgumentError,
    );
  });
}
