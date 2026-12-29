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

final class _Host implements QueueWorkerHost {
  final List<List<int>> receives = [];
  final List<String> steps = [];
  final List<QueueWorkerLine> lines = [];
  final Map<int, QueueAdmission> admissions = {};
  final Map<int, Error> failures = {};
  final Map<int, Completer<void>> held = {};
  Error? receiveFailure;

  @override
  Future<List<int>> receive(int max, Duration lease, Duration wait, QueueWorkerLine? line) async {
    steps.add('receive $max ${lease.inMilliseconds} ${wait.inMilliseconds}');
    if (receiveFailure case final failure?) throw failure;
    return receives.isEmpty ? const [] : receives.removeAt(0);
  }

  @override
  Future<void> extend({required int id, required Duration lease, required QueueWorkerLine line}) async =>
      steps.add('extend $id');

  @override
  Future<void> acknowledge({required int id, required QueueWorkerLine line}) async => steps.add('ack $id');

  @override
  Future<void> publish({required int id, required bool isDead, required QueueWorkerLine line}) async =>
      steps.add('publish $id ${isDead ? 'dead' : 'back'}');

  @override
  Future<void> park({
    required int id,
    required int attempt,
    required Duration delay,
    required QueueWorkerLine line,
  }) async => steps.add('park $id $attempt ${delay.inMilliseconds}');

  @override
  void log(QueueWorkerLine line) => lines.add(line);

  @override
  void forget(List<int> ids) => steps.add('forget $ids');

  @override
  Future<List<QueueAdmission>> admit(List<int> ids) async =>
      ids.map((id) => admissions[id] ?? const QueueAdmission.ready()).toList();

  @override
  Future<void> run(List<int> ids) async {
    steps.add('run $ids');
    if (held[ids.first] case final hold?) await hold.future;
    if (failures[ids.first] case final failure?) throw failure;
  }

  @override
  List<QueueSettlement> failed({required List<int> ids, required Object error, required StackTrace stackTrace}) {
    steps.add('failed $ids ${error.runtimeType}');
    return ids.map<QueueSettlement>((_) => const QueueParked(attempt: 2, delay: Duration(seconds: 3))).toList();
  }
}

Future<QueueWorkerHandle> _worker({required _Host host, int concurrency = 1, int size = 1, Duration? timeout}) async {
  final worker = await QueueWorkerHandle.initialize(
    host: host,
    queue: 'mail',
    concurrency: concurrency,
    size: size,
    lease: const Duration(minutes: 1),
    wait: const Duration(seconds: 5),
    timeout: timeout ?? const Duration(seconds: 5),
  );
  addTearDown(worker.dispose);
  return worker;
}

void main() {
  test('runs what a turn receives in groups and acknowledges each message', () async {
    // Arrange
    final host = _Host()..receives.add([0, 1, 2]);
    final worker = await _worker(host: host, concurrency: 2, size: 2);

    // Act
    final received = await worker.turn(Duration.zero);
    await worker.settled();

    // Assert
    expect(received, 3);
    expect(host.steps.first, 'receive 4 60000 0');
    expect(
      host.steps,
      containsAll(['run [0, 1]', 'run [2]', 'ack 0', 'ack 1', 'ack 2', 'forget [0, 1]', 'forget [2]']),
    );
  });

  test('settles a message that does not run, then its group, as the host says', () async {
    // Arrange
    final host = _Host()
      ..receives.add([0, 1])
      ..admissions[0] = const QueueAdmission.settled(settlement: QueueBuried('unreadable'))
      ..failures[1] = StateError('broke');
    final worker = await _worker(host: host, size: 2);

    // Act
    await worker.turn(Duration.zero);
    await worker.settled();

    // Assert
    expect(host.steps, [
      'receive 2 60000 0',
      'publish 0 dead',
      'ack 0',
      'run [1]',
      'failed [1] StateError',
      'park 1 2 3000',
      'ack 1',
      'forget [0, 1]',
    ]);
    expect(host.lines.single.message, 'job moved to the dead-letter queue');
    expect(host.lines.single.style, QueueLineStyle.error);
    expect(host.lines.single.fields, {'queue': 'mail', 'reason': 'unreadable'});
  });

  test('keeps the slot of a handler past its timeout until it ends', () async {
    // Arrange
    final hold = Completer<void>();
    final host = _Host()
      ..receives.addAll([
        [0],
        [1],
      ])
      ..held[0] = hold;
    final worker = await _worker(host: host, timeout: const Duration(milliseconds: 50));

    // Act
    await worker.turn(Duration.zero);
    await worker.settled();
    final whileRunning = await worker.turn(Duration.zero);
    hold.complete();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final afterwards = await worker.turn(Duration.zero);
    await worker.settled();

    // Assert
    expect(whileRunning, 0);
    expect(afterwards, 1);
    expect(host.steps, contains('failed [0] TimeoutException'));
    expect(host.steps.where((step) => step.startsWith('receive')), hasLength(2));
  });

  test('answers no count for a turn whose receive failed', () async {
    // Arrange
    final host = _Host()..receiveFailure = StateError('down');
    final worker = await _worker(host: host);

    // Act
    final received = await worker.turn(Duration.zero);

    // Assert
    expect(received, isNull);
  });
}
