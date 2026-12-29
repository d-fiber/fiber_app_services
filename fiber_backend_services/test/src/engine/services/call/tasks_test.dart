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
import 'dart:convert';
import 'dart:isolate';

import 'package:fiber_backend_services/src/engine/services.dart';
import 'package:test/test.dart';

const int probeTask = 0x1003;

/// How a task the engine ran on a lane settled.
final class Settled {
  /// 0 for an answer, 1 for a failure, 2 when no settle came in time.
  final int outcome;

  /// The answer or the failure.
  final List<int> bytes;

  Settled({required this.outcome, required this.bytes});
}

Future<Settled> runTask({required int lane, required int deadlineMs, required List<int> payload}) async {
  final answer = await ServiceMailbox.call(
    probeTask,
    (arguments) => arguments
      ..u32(lane)
      ..u32(deadlineMs)
      ..bytes(payload),
  );
  final outcome = answer.u8();
  return Settled(outcome: outcome, bytes: outcome == 2 ? const [] : answer.bytes());
}

Future<void> serveThenEnd(SendPort events) async {
  final ready = ReceivePort();
  ServiceMailbox.serve(7, (_) {
    events.send('took');
    Isolate.exit();
  });
  events.send('serving');
  await ready.first;
}

void main() {
  tearDown(ServiceMailbox.dispose);

  test('runs a task of a lane this isolate serves and settles it with the answer of its handler', () async {
    final attempts = <int>[];
    ServiceMailbox.serve(1, (task) {
      attempts.add(task.attempt);
      return [...task.payload, 9];
    });

    final settled = await runTask(lane: 1, deadlineMs: 5000, payload: [1, 2]);

    expect(settled.outcome, 0);
    expect(settled.bytes, [1, 2, 9]);
    expect(attempts, [1]);
  });

  test('settles a task whose handler throws as a failure with the text of the error', () async {
    ServiceMailbox.serve(2, (_) async => throw StateError('the job broke'));

    final settled = await runTask(lane: 2, deadlineMs: 5000, payload: const []);

    expect(settled.outcome, 1);
    expect(utf8.decode(settled.bytes), contains('the job broke'));
  });

  test('takes back a task past its deadline, which the handler sees cancelled', () async {
    final seen = Completer<ServiceTask>();
    ServiceMailbox.serve(3, (task) {
      seen.complete(task);
      return Completer<List<int>>().future;
    });

    final settled = await runTask(lane: 3, deadlineMs: 100, payload: const []);
    final task = await seen.future;
    await task.cancelled.timeout(const Duration(seconds: 5));

    expect(settled.outcome, 2);
    expect(task.isCancelled, isTrue);
  });

  test('runs many tasks at once, each settled with its own answer', () async {
    ServiceMailbox.serve(4, (task) async {
      await Future<void>.delayed(Duration(milliseconds: task.payload.single % 5));
      return task.payload;
    });

    final settled = await Future.wait([
      for (var index = 0; index < 300; index++) runTask(lane: 4, deadlineMs: 10000, payload: [index % 256]),
    ]);

    expect(settled.map((one) => one.outcome).toSet(), {0});
    expect(settled.map((one) => one.bytes.single).toList(), [for (var index = 0; index < 300; index++) index % 256]);
  });

  test('hands a task no isolate serves any more to nobody, so it times out', () async {
    ServiceMailbox.serve(5, (task) => task.payload)
      ..leave()
      ..leave();
    final settled = await runTask(lane: 5, deadlineMs: 150, payload: const [1]);

    expect(settled.outcome, 2);
  });

  test('refuses to serve one lane twice', () {
    ServiceMailbox.serve(6, (task) => task.payload);

    expect(() => ServiceMailbox.serve(6, (task) => task.payload), throwsStateError);
  });

  test('hands the task of an isolate that ended with it to another isolate of the lane', () async {
    final events = ReceivePort();
    addTearDown(events.close);
    final heard = StreamIterator(events);
    await Isolate.spawn(serveThenEnd, events.sendPort);
    expect(await heard.moveNext() && heard.current == 'serving', isTrue);
    final attempts = <int>[];
    final running = runTask(lane: 7, deadlineMs: 10000, payload: [4]);
    expect(await heard.moveNext() && heard.current == 'took', isTrue);

    ServiceMailbox.serve(7, (task) {
      attempts.add(task.attempt);
      return [5];
    });
    final settled = await running;

    expect(settled.outcome, 0);
    expect(settled.bytes, [5]);
    expect(attempts, [2]);
  });
}
