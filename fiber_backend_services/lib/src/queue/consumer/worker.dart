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

import 'package:fiber_backend_services/src/diagnostics/logging/logger.dart';
import 'package:fiber_backend_services/src/engine/services.dart'
    show
        QueueAdmission,
        QueueBuried,
        QueueLineStyle,
        QueueSettlement,
        QueueWorkerHandle,
        QueueWorkerHost,
        QueueWorkerLine;
import 'package:fiber_backend_services/src/queue/brokers/broker.dart';
import 'package:fiber_backend_services/src/queue/consumer/job_judge.dart';
import 'package:fiber_backend_services/src/queue/job/envelope.dart';
import 'package:fiber_backend_services/src/queue/job/queue_message.dart';
import 'package:fiber_backend_services/src/queue/queue_client.dart';
import 'package:fiber_backend_services/src/queue/sending/delayed/delayed_jobs.dart';
import 'package:fiber_backend_services/src/support/failure_log.dart';
import 'package:fiber_backend_services/src/support/job_seal.dart';
import 'package:fiber_backend_services/src/types/models/json_model.dart';

/// The logger of the queue package, whose lines carry `queue` as their
/// subject.
const Logger _log = Logger('queue');

/// The consumer of one queue on this instance.
///
/// A job is only worth its push once something runs it, on whichever
/// instance has room, without running more at once than the queue allows,
/// and without losing it when the handler throws, the instance dies or the
/// server stops.
///
/// The engine runs the loop: it keeps up to `concurrency` handlers running,
/// asks the broker for as many messages as there are free slots, hands them
/// to the handler in groups of its size, keeps them hidden while they run,
/// and settles each message once its group is done:
///
/// | End | Settlement |
/// | --- | --- |
/// | success | acknowledged |
/// | failure with attempts left | parked at the next attempt, for the retry wait |
/// | `JobSnoozed`, over the rate limit, or a rate limit not read | parked at the same attempt |
/// | sealed under a key this instance does not hold | parked at the next attempt, a minute at least |
/// | failure on the last attempt, `JobDiscarded`, unreadable | buried |
///
/// This class is its hands in Dart: it calls the broker, the delayed jobs,
/// `JobJudge` and the handler when the engine asks, in the zone it was
/// built in, and writes the lines the engine gives it. A handler past its
/// timeout is settled as failed but keeps its slot until it really ends:
/// Dart cannot stop it. A message that cannot be settled at all is left to
/// the broker, which hands it out again once its visibility runs out.
///
/// `QueueClient.worker` builds one per queue, and `QueueCapability.initialize`
/// starts them with the lifecycle; a test calls [turn] directly.
///
/// ```dart
/// final worker = await Worker.initialize(queue, broker: broker, delayed: delayed);
/// await worker.turn(wait: Duration.zero);
/// await worker.settled();
/// worker.dispose();
/// ```
final class Worker<T extends JsonModel> {
  /// The queue consumed.
  final QueueClient<T> queue;

  /// The broker the messages come from.
  final Broker broker;

  /// How long a message stays hidden from other instances without news of
  /// its handler: the visibility asked at each receive, and renewed every
  /// third of it while the handler runs.
  final Duration lease;

  /// The lease of every queue, one minute.
  ///
  /// Short enough that the job of a dead instance comes back within a
  /// minute, long enough that a renewal lost to a slow network does not let
  /// it go: two more renewals come before it runs out. Pub/Sub refuses a
  /// deadline under ten seconds.
  static const Duration defaultLease = Duration(minutes: 1);

  /// The longest one call to the broker waits for a first message.
  static const Duration wait = Duration(seconds: 5);

  /// The worker in the engine.
  late final QueueWorkerHandle _handle;

  /// What the last receive threw, which [turn] throws again.
  Object? _receiveError;

  /// The trace of [_receiveError].
  StackTrace? _receiveTrace;

  /// A worker consuming [queue] from [broker], hiding the messages it holds
  /// for [lease] at a time, once [initialize] gave it its handle.
  Worker._({required this.queue, required this.broker, required this.lease});

  /// A worker consuming [queue] from [broker], parking in [delayed], and
  /// hiding the messages it holds for [lease] at a time.
  static Future<Worker<T>> initialize<T extends JsonModel>(
    QueueClient<T> queue, {
    required Broker broker,
    required DelayedJobs delayed,
    Duration lease = defaultLease,
  }) async {
    final worker = Worker<T>._(queue: queue, broker: broker, lease: lease);
    worker._handle = await QueueWorkerHandle.initialize(
      host: _Hands<T>(worker: worker, delayed: delayed),
      queue: queue.name,
      concurrency: queue.maxConcurrency,
      size: queue.handler.size,
      lease: lease,
      wait: wait,
      timeout: queue.processingTimeout,
    );
    return worker;
  }

  /// Starts consuming.
  void start() => _handle.start();

  /// Stops asking for messages, and waits up to [grace] for the handlers
  /// running.
  ///
  /// A message received after the stop is published again at once rather
  /// than run. A handler still running after [grace] is left behind: its
  /// lease is no longer renewed, and its message comes back after one
  /// lease.
  Future<void> stop({Duration grace = const Duration(seconds: 8)}) => _handle.stop(grace);

  /// Runs one turn: receives what fits in the free slots and starts it.
  ///
  /// Answers how many messages were received, waiting up to [wait] for a
  /// first one, and throws what the broker threw. The loop runs it, and
  /// `QueueCapability.drain` calls it without a wait to empty a queue
  /// without starting the loop. A turn with every slot taken answers zero at
  /// once, without asking the broker, so that no more handlers run than the
  /// concurrency of the queue.
  Future<int> turn({Duration wait = Worker.wait}) async {
    final received = await _handle.turn(wait);
    if (received != null) return received;
    final error = _receiveError ?? StateError('The broker of ${queue.name} did not answer.');
    final trace = _receiveTrace ?? StackTrace.current;
    _receiveError = null;
    _receiveTrace = null;
    Error.throwWithStackTrace(error, trace);
  }

  /// Waits for every handler started so far.
  Future<void> settled() => _handle.settled();

  /// Drops the worker in the engine, once it is stopped.
  void dispose() => _handle.dispose();
}

/// A message the worker holds: as the broker delivered it, and as it was
/// read once admitted to run.
final class _Held<T extends JsonModel> {
  /// As the broker delivered it.
  final ReceivedMessage delivery;

  /// As it was read, once admitted to run.
  QueueMessage<T>? message;

  /// The message [delivery].
  _Held(this.delivery);
}

/// What the engine asks of a [Worker].
final class _Hands<T extends JsonModel> implements QueueWorkerHost {
  /// The worker.
  final Worker<T> worker;

  /// Where a message waits for its next attempt.
  final DelayedJobs delayed;

  /// What becomes of each message: readable or not, held back by the rate
  /// limit, and how it ends when its handler throws.
  final JobJudge<T> _judge;

  /// The zone the worker was built in, where the code of the project runs.
  final Zone _zone;

  /// The messages held, by the number given to each.
  final Map<int, _Held<T>> _held = {};

  /// The number of the next message received.
  int _next = 0;

  /// The hands of [worker], parking in [delayed].
  _Hands({required this.worker, required this.delayed}) : _judge = JobJudge(worker.queue), _zone = Zone.current;

  /// The queue consumed.
  QueueClient<T> get _queue => worker.queue;

  /// The broker of the worker.
  Broker get _broker => worker.broker;

  /// The delivery of [id].
  ReceivedMessage _delivery(int id) => _held[id]!.delivery;

  /// Runs [step] in the zone of the worker, writing [line] when it throws.
  Future<R> _step<R>({required QueueWorkerLine? line, required Future<R> Function() step}) => _inZone(() async {
    try {
      return await step();
    } on Object catch (error, stackTrace) {
      if (line != null) _write(line: line, error: error, stackTrace: stackTrace);
      rethrow;
    }
  });

  /// Runs [work] in the zone of the worker, and throws here what it threw.
  ///
  /// A future that fails in the zone of a test, an error zone, cannot hand
  /// its error to the engine waiting in another: the error would be
  /// reported as uncaught there. So the zone answers a failure as a value,
  /// thrown again on this side.
  Future<R> _inZone<R>(Future<R> Function() work) async {
    final outcome = await _zone.run<Future<Object>>(() async {
      try {
        return _Kept(await work());
      } on Object catch (error, stackTrace) {
        return _Thrown(error: error, stackTrace: stackTrace);
      }
    });
    if (outcome is _Thrown) Error.throwWithStackTrace(outcome.error, outcome.stackTrace);
    return (outcome as _Kept).value as R;
  }

  /// Writes [line], with the [error] of the step it goes with.
  void _write({required QueueWorkerLine line, required Object? error, required StackTrace? stackTrace}) {
    switch (line.style) {
      case QueueLineStyle.failure:
        _log.failure(line.message, line.fields, error!, stackTrace!);
      case QueueLineStyle.reason:
        _log.warning(message: line.message, fields: {...line.fields, 'reason': '$error'});
      case QueueLineStyle.info:
        _log.info(message: line.message, fields: line.fields);
      case QueueLineStyle.error:
        final text = line.error;
        _log.error(message: line.message, fields: line.fields, error: text == null ? null : _HostFault(text));
    }
  }

  @override
  Future<List<int>> receive(int max, Duration lease, Duration wait, QueueWorkerLine? line) async {
    final List<ReceivedMessage> deliveries;
    try {
      deliveries = await _step(
        line: line,
        step: () => _broker.receive(queue: _queue.name, max: max, visibility: lease, wait: wait),
      );
    } on Object catch (error, stackTrace) {
      worker
        .._receiveError = error
        .._receiveTrace = stackTrace;
      rethrow;
    }
    return deliveries.map(_hold).toList();
  }

  /// Holds [delivery] and answers its number.
  int _hold(ReceivedMessage delivery) {
    final id = _next++;
    _held[id] = _Held(delivery);
    return id;
  }

  @override
  Future<void> extend({required int id, required Duration lease, required QueueWorkerLine line}) => _step(
    line: line,
    step: () => _broker.extend(queue: _queue.name, message: _delivery(id), visibility: lease),
  );

  @override
  Future<void> acknowledge({required int id, required QueueWorkerLine line}) => _step(
    line: line,
    step: () => _broker.acknowledge(queue: _queue.name, message: _delivery(id)),
  );

  @override
  Future<void> publish({required int id, required bool isDead, required QueueWorkerLine line}) => _step(
    line: line,
    step: () {
      final delivery = _delivery(id);
      if (isDead) return _broker.publish(queue: _queue.deadLetterName, body: delivery.body);
      return _broker.publish(queue: _queue.name, body: _handedBack(delivery));
    },
  );

  @override
  Future<void> park({required int id, required int attempt, required Duration delay, required QueueWorkerLine line}) =>
      _step(
        line: line,
        step: () {
          final next = Envelope.decode(_delivery(id).body).at(attempt);
          return delayed.park(queue: _queue.name, body: next.encode(), delay: delay);
        },
      );

  @override
  void log(QueueWorkerLine line) => _write(line: line, error: null, stackTrace: null);

  @override
  void forget(List<int> ids) {
    for (final id in ids) {
      _held.remove(id);
    }
  }

  @override
  Future<List<QueueAdmission>> admit(List<int> ids) => _inZone(() async {
    final admissions = <QueueAdmission>[];
    for (final id in ids) {
      admissions.add(await _admit(_held[id]!));
    }
    return admissions;
  });

  /// What becomes of [held] before its group runs: unopened, unreadable,
  /// held back by the rate limit, or ready, its message kept.
  Future<QueueAdmission> _admit(_Held<T> held) async {
    final QueueMessage<T>? message;
    try {
      message = _judge.read(held.delivery);
    } on UnknownSealKey catch (error) {
      return QueueAdmission.settled(settlement: _judge.unopened(held.delivery, error));
    }
    if (message == null) return const QueueAdmission.settled(settlement: QueueBuried('unreadable'));
    if (await _judge.throttled(message) case final throttle?) {
      return QueueAdmission.settled(settlement: throttle.parking, isHoldingQueue: throttle.isQueueHeld);
    }
    held.message = message;
    return const QueueAdmission.ready();
  }

  /// The messages of [ids], admitted to run.
  List<QueueMessage<T>> _messages(List<int> ids) => ids.map((id) => _held[id]!.message!).toList();

  @override
  Future<void> run(List<int> ids) => _inZone(() {
    final messages = _messages(ids);
    return Future.sync(() => _queue.handler.run(messages));
  });

  @override
  List<QueueSettlement> failed({required List<int> ids, required Object error, required StackTrace stackTrace}) =>
      _zone.run(
        () => _messages(ids).map((message) => _judge.failed(message, error, stackTrace)).toList(),
      );

  /// The body a stopping worker publishes back for [message]: its envelope
  /// at the attempt of this delivery, the attempt of its envelope plus the
  /// deliveries the broker made without an acknowledgement, or the body as
  /// it came when it is not one or the broker counts no delivery before.
  ///
  /// Published as it came, it would start a new count: a job that ends
  /// every instance it runs on, received again during a deploy, would
  /// forget those deliveries and never reach the dead-letter queue.
  static String _handedBack(ReceivedMessage message) {
    if (message.redeliveries == 0) return message.body;
    try {
      final envelope = Envelope.decode(message.body);
      return envelope.at(envelope.attempt + message.redeliveries).encode();
    } on FormatException {
      return message.body;
    }
  }
}

/// What a step answered in the zone of the worker.
final class _Kept {
  /// What the step answered.
  final Object? value;

  /// The answer [value].
  const _Kept(this.value);
}

/// What a step threw in the zone of the worker.
final class _Thrown {
  /// What it threw.
  final Object error;

  /// Where.
  final StackTrace stackTrace;

  /// The [error] thrown, with its [stackTrace].
  const _Thrown({required this.error, required this.stackTrace});
}

/// A failure of the engine around a group, written with its text.
final class _HostFault {
  /// What the engine said.
  final String text;

  /// The failure of [text].
  const _HostFault(this.text);

  @override
  String toString() => text;
}
