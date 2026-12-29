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
import 'dart:isolate';

import 'package:fiber_backend_services/src/engine/services.dart';
import 'package:test/test.dart';

const int probeEcho = 0x1001;
const int probeTicks = 0x1002;

Future<KitReader> echo(int waitMs, List<int> bytes) => ServiceMailbox.call(
  probeEcho,
  (arguments) => arguments
    ..u32(waitMs)
    ..bytes(bytes),
);

ServiceStream ticks(int count, int everyMs, void Function(int) onTick) => ServiceMailbox.stream(
  probeTicks,
  (arguments) => arguments
    ..u32(count)
    ..u32(everyMs),
  (event) => onTick(event.u32()),
);

Future<void> callThenReturn(SendPort done) async {
  final answer = await echo(20, [7]);
  done.send(answer.bytes());
}

Future<void> tickThenEnd(SendPort ticked) async {
  final first = Completer<void>();
  ticks(1000, 100, (_) {
    if (!first.isCompleted) first.complete();
  });
  await first.future;
  Isolate.exit(ticked, true);
}

void main() {
  tearDown(ServiceMailbox.dispose);

  test('answers a call once Rust has waited', () async {
    final answer = await echo(20, [1, 2, 3]);

    expect(answer.bytes(), [1, 2, 3]);
  });

  test(
    'answers each of many calls in flight at once with its own bytes',
    () async {
      final answers = await Future.wait([
        for (var index = 0; index < 500; index++) echo(index % 7, [index % 256]),
      ]);

      expect(
        [for (final answer in answers) answer.bytes().single],
        [for (var index = 0; index < 500; index++) index % 256],
      );
    },
  );

  test('streams the events of a call, then its answer', () async {
    final received = <int>[];

    final answer = await ticks(4, 2, received.add).done;

    expect(received, [0, 1, 2, 3]);
    expect(answer.u32(), 4);
  });

  test('stops a cancelled stream, which then gets no event', () async {
    final received = <int>[];
    final first = Completer<void>();
    final stream = ticks(10000, 2, (index) {
      received.add(index);
      if (!first.isCompleted) first.complete();
    });
    await first.future;

    stream.cancel();
    final atCancel = received.length;
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(received.length, atCancel);
    expect(
      await stream.done.then((_) => 'answered').timeout(const Duration(milliseconds: 50), onTimeout: () => 'none'),
      'none',
    );
  });

  test('fails a call whose arguments the services refuse', () async {
    await expectLater(
      ServiceMailbox.call(probeEcho, (arguments) => arguments.u8(1)),
      throwsA(
        isA<KitFailure>().having((f) => f.kind, 'kind', KitFailureKind.invalid),
      ),
    );
  });

  test('fails the calls still waiting when the mailbox closes, and opens '
      'another one on the next call', () async {
    final waiting = echo(5000, [1]);

    ServiceMailbox.dispose();

    await expectLater(waiting, throwsA(isA<StateError>()));
    expect((await echo(0, [2])).bytes(), [2]);
  });

  test('lets an isolate end once its calls are answered', () async {
    final done = ReceivePort();
    final exited = ReceivePort();
    addTearDown(done.close);
    addTearDown(exited.close);

    await Isolate.spawn(
      callThenReturn,
      done.sendPort,
      onExit: exited.sendPort,
    );

    expect(await done.first, [7]);
    await exited.first.timeout(const Duration(seconds: 5));
  });

  test('never wakes an isolate that ended with a stream still running', () async {
    final ticked = ReceivePort();
    addTearDown(ticked.close);

    await Isolate.spawn(tickThenEnd, ticked.sendPort);
    final isEnded = await ticked.first;
    await Future<void>.delayed(const Duration(milliseconds: 500));

    expect(isEnded, isTrue);
    expect((await echo(0, [3])).bytes(), [3]);
  });
}
