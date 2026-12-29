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

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';
import 'package:fiber_backend_services/src/engine/services/call/mailbox.dart';
import 'package:fiber_backend_services/src/engine/services/clients/postgres/postgres.dart';

/// The operations of the delayed jobs and the outbox, `0x2060` to `0x206F`.
abstract final class _Op {
  /// `QUEUE_SENDING_INITIALIZE`.
  static const int initialize = 0x2060;

  /// `QUEUE_SENDING_PROMOTE`.
  static const int promote = 0x2061;

  /// `QUEUE_SENDING_RELAY`.
  static const int relay = 0x2062;

  /// `QUEUE_SENDING_START`.
  static const int start = 0x2063;

  /// `QUEUE_SENDING_STOP`.
  static const int stop = 0x2064;

  /// `QUEUE_SENDING_DISPOSE`.
  static const int dispose = 0x2065;

  /// `QUEUE_DEPART_PLAN`.
  static const int departPlan = 0x2066;

  /// `QUEUE_STATEMENT`.
  static const int statement = 0x2067;

  /// `QUEUE_GATE_KEY`.
  static const int gateKey = 0x2068;

  /// `QUEUE_DRAIN_NEXT`.
  static const int drainNext = 0x2069;

  /// `QUEUE_DEAD_TAKE`.
  static const int deadTake = 0x206A;

  /// `QUEUE_DEAD_SWEEP_OPEN`.
  static const int sweepOpen = 0x206B;

  /// `QUEUE_DEAD_SWEEP_NEXT`.
  static const int sweepNext = 0x206C;

  /// `QUEUE_DEAD_SWEEP_CLOSE`.
  static const int sweepClose = 0x206D;
}

/// The gate a job passes when it leaves: one job of [key] within [span]
/// for a unique gate, the last job of [key] after a quiet of [span] for a
/// debounce.
///
/// ```dart
/// const gate = QueueJobGate.unique('account-42', span: Duration(hours: 1));
/// ```
final class QueueJobGate {
  /// The key the jobs of the gate share.
  final String key;

  /// How long the gate holds its key, or the quiet of a debounce.
  final Duration span;

  /// Whether this is a debounce rather than a unique gate.
  final bool isDebounce;

  /// The gate that lets one job of [key] through within [span].
  const QueueJobGate.unique({required this.key, required this.span}) : isDebounce = false;

  /// The gate that runs the last job of [key] once [span] of quiet passed.
  const QueueJobGate.debounce({required this.key, required this.span}) : isDebounce = true;
}

/// A job of a push, its envelope [body] and its [gate], if any.
///
/// ```dart
/// final job = DepartingJob(body: body, gate: const QueueJobGate.unique('k', span: Duration(minutes: 5)));
/// ```
final class DepartingJob {
  /// The envelope of the job.
  final String body;

  /// Its gate, or `null` when it leaves freely.
  final QueueJobGate? gate;

  /// The job [body], passing [gate] when it leaves.
  const DepartingJob({required this.body, this.gate});
}

/// Writes [jobs]: their count, then each body, gate kind, key and span.
void _writeJobs({required KitWriter arguments, required List<DepartingJob> jobs}) {
  arguments.u32(jobs.length);
  for (final job in jobs) {
    final gate = job.gate;
    arguments
      ..text(job.body)
      ..u8(gate == null ? 0 : (gate.isDebounce ? 2 : 1))
      ..text(gate?.key ?? '')
      ..i64(gate?.span.inMicroseconds ?? 0);
  }
}

/// What [QueueDeparture] asks of the services for the jobs of a push: the
/// broker, the locks of the unique jobs, the sorted set of Valkey, the
/// connection of the database and the lines to log.
///
/// The engine decides what each job does, in one call that answers at
/// once; this only does the I/O, and its errors go back to the push as
/// they were thrown.
abstract interface class QueueDepartureHost {
  /// Publishes [body] to [queue].
  Future<void> publish({required String queue, required String body});

  /// Takes the lock [key] for [token] for [hold] when it is free or held by
  /// [token] already, and answers whether [token] holds it.
  Future<bool> lock({required String key, required String token, required Duration hold});

  /// Frees the lock [key] while [token] holds it.
  Future<void> unlock({required String key, required String token});

  /// Parks [body] of the job [id] for [queue] in Valkey for [delay].
  Future<void> park({required String queue, required String body, required String id, required Duration delay});

  /// Parks [body] of the job [id] for [queue] in Valkey for [quiet], in
  /// place of the job of [key], the pointer living [lease] longer.
  Future<void> debounce({
    required String queue,
    required String key,
    required String body,
    required String id,
    required Duration quiet,
    required Duration lease,
  });

  /// Runs [sql] with [parameters] on the database, outside any transaction
  /// of the caller unless it holds one.
  Future<void> execute({required String sql, required List<Object> parameters});

  /// Writes [line].
  void log(QueueSendingLine line);
}

/// What the host does for one job of a push: the lock to take first, for
/// a unique job, then how the job leaves.
final class _Step {
  /// The key of the lock to take first, `null` for a job of no unique gate.
  final String? lock;

  /// The token the lock is taken under, the id of the job.
  final String token;

  /// How long the lock holds, in microseconds.
  final int holdUs;

  /// How the job leaves: 0 published, 1 parked in Valkey, 2 debounced in
  /// Valkey, 3 written by [sql].
  final int kind;

  /// The id of the job parked or debounced.
  final String id;

  /// The debounce key.
  final String key;

  /// The delay of a park or the quiet of a debounce, in microseconds.
  final int microseconds;

  /// The lease of a due job, for the pointer of a debounce, in
  /// microseconds.
  final int leaseUs;

  /// The statement of a job written to the delayed jobs of Postgres.
  final String sql;

  /// Its parameters.
  final List<Object> parameters;

  const _Step({
    required this.lock,
    required this.token,
    required this.holdUs,
    required this.kind,
    this.id = '',
    this.key = '',
    this.microseconds = 0,
    this.leaseUs = 0,
    this.sql = '',
    this.parameters = const [],
  });

  /// The step [answer] reads next.
  factory _Step.read(KitReader answer) {
    final isLocked = answer.boolean();
    final lock = isLocked ? answer.text() : null;
    final token = isLocked ? answer.text() : '';
    final holdUs = isLocked ? answer.i64() : 0;
    return switch (answer.u8()) {
      0 => _Step(lock: lock, token: token, holdUs: holdUs, kind: 0),
      1 => _Step(lock: lock, token: token, holdUs: holdUs, kind: 1, id: answer.text(), microseconds: answer.i64()),
      2 => _Step(
        lock: lock,
        token: token,
        holdUs: holdUs,
        kind: 2,
        key: answer.text(),
        id: answer.text(),
        microseconds: answer.i64(),
        leaseUs: answer.i64(),
      ),
      final kind => _Step(
        lock: lock,
        token: token,
        holdUs: holdUs,
        kind: kind,
        sql: answer.text(),
        parameters: _readParameters(answer),
      ),
    };
  }
}

/// Reads parameters: their count, then each `u8` 0 and a text, or `u8` 1
/// and an integer.
List<Object> _readParameters(KitReader answer) => [
  for (var left = answer.u32(); left > 0; left--)
    if (answer.u8() == 0) answer.text() else answer.i64(),
];

/// The jobs of a push outside a transaction, sent through their gate to
/// the broker or to the delayed jobs.
///
/// The engine plans the whole push in one call that answers at once, by
/// the rules of the relay of the outbox, and this runs the plan through
/// [host]: a unique job takes its lock first and is dropped, with a line,
/// while another job holds it, and frees it again when it fails to leave;
/// the jobs leave a group at a time, and a group in which a job fails
/// throws the failure that came first once the group is over.
///
/// ```dart
/// final departure = QueueDeparture(host: host, isDurable: true, prefix: '');
/// await departure.send('mail', [DepartingJob(body: body)], delay: Duration.zero);
/// ```
final class QueueDeparture {
  /// What does the I/O.
  final QueueDepartureHost host;

  /// Whether the delayed jobs wait in Postgres.
  final bool isDurable;

  /// The prefix of the keys of Valkey.
  final String prefix;

  /// The departures through [host], parking in Postgres when [isDurable]
  /// and in Valkey otherwise, the locks under [prefix].
  const QueueDeparture({required this.host, required this.isDurable, required this.prefix});

  /// Sends [jobs] to [queue] after [delay], each through its gate.
  ///
  /// Throws a [FormatException] before anything leaves when a job that
  /// passes a gate or waits carries no envelope, and otherwise what the
  /// host threw for the first job that failed in the first group in which
  /// one did.
  Future<void> send({required String queue, required List<DepartingJob> jobs, required Duration delay}) async {
    final answer = kitCall(
      op: _Op.departPlan,
      write: (arguments) {
        arguments
          ..u8(isDurable ? 1 : 0)
          ..text(prefix)
          ..text(queue)
          ..i64(delay.inMicroseconds);
        _writeJobs(arguments: arguments, jobs: jobs);
      },
    );
    if (answer.u8() != 0) {
      final message = answer.text();
      answer.end();
      throw FormatException(message);
    }
    final group = answer.u32();
    final duplicate = answer.text();
    final unfreed = answer.text();
    final steps = [for (var left = answer.u32(); left > 0; left--) _Step.read(answer)];
    answer.end();
    if (steps.length == 1) {
      return _one(step: steps.single, queue: queue, body: jobs.single.body, duplicate: duplicate, unfreed: unfreed);
    }
    for (var start = 0; start < steps.length; start += group) {
      Object? first;
      StackTrace firstTrace = StackTrace.empty;
      await Future.wait([
        for (var index = start; index < steps.length && index < start + group; index++)
          _one(
            step: steps[index],
            queue: queue,
            body: jobs[index].body,
            duplicate: duplicate,
            unfreed: unfreed,
          ).catchError((Object error, StackTrace trace) {
            if (first == null) {
              first = error;
              firstTrace = trace;
            }
          }),
      ]);
      if (first case final error?) Error.throwWithStackTrace(error, firstTrace);
    }
  }

  /// Runs [step] for [body] of [queue], logging [duplicate] for a job
  /// dropped and [unfreed] for a lock left held.
  Future<void> _one({
    required _Step step,
    required String queue,
    required String body,
    required String duplicate,
    required String unfreed,
  }) async {
    final lock = step.lock;
    if (lock == null) return _leave(step: step, queue: queue, body: body);
    if (!await host.lock(
      key: lock,
      token: step.token,
      hold: Duration(microseconds: step.holdUs),
    )) {
      host.log(
        QueueSendingLine(scope: 'queue', level: QueueSendingLevel.info, message: duplicate, fields: {'queue': queue}),
      );
      return;
    }
    try {
      await _leave(step: step, queue: queue, body: body);
    } on Object {
      try {
        await host.unlock(key: lock, token: step.token);
      } on Object catch (reason) {
        host.log(
          QueueSendingLine(
            scope: 'queue',
            level: QueueSendingLevel.warning,
            message: unfreed,
            fields: {'queue': queue, 'reason': '$reason'},
          ),
        );
      }
      rethrow;
    }
  }

  /// Sends [body] of [queue] on as [step] says.
  Future<void> _leave({required _Step step, required String queue, required String body}) => switch (step.kind) {
    0 => host.publish(queue: queue, body: body),
    1 => host.park(
      queue: queue,
      body: body,
      id: step.id,
      delay: Duration(microseconds: step.microseconds),
    ),
    2 => host.debounce(
      queue: queue,
      key: step.key,
      body: body,
      id: step.id,
      quiet: Duration(microseconds: step.microseconds),
      lease: Duration(microseconds: step.leaseUs),
    ),
    _ => host.execute(sql: step.sql, parameters: step.parameters),
  };
}

/// A statement of the queues the host runs on its own connection, in the
/// transaction it holds when there is one, with its `$1`-style
/// [parameters], each a `String` or an `int`.
///
/// The engine writes the text and the parameters, so that every binding
/// writes the tables of the queues the same way.
///
/// ```dart
/// final park = QueueStatement.park(queue: 'mail', body: body, delay: const Duration(seconds: 30));
/// await connection.execute(park.sql, park.parameters);
/// ```
final class QueueStatement {
  /// The text of the statement.
  final String sql;

  /// Its parameters, in order.
  final List<Object> parameters;

  const QueueStatement._({required this.sql, required this.parameters});

  /// The statement that parks [body] for [queue], due after [delay].
  ///
  /// Throws a [FormatException] when [body] is no envelope of a job.
  factory QueueStatement.park({required String queue, required String body, required Duration delay}) =>
      QueueStatement._of(
        (arguments) => arguments
          ..u8(0)
          ..text(queue)
          ..text(body)
          ..i64(delay.inMicroseconds),
      );

  /// The statement that cancels the delayed job [id], answering a row when
  /// it did.
  factory QueueStatement.cancelDelayed(String id) => QueueStatement._of(
    (arguments) => arguments
      ..u8(1)
      ..text(id),
  );

  /// The statement that writes [jobs] for [queue] in the outbox, due after
  /// [delay], in their order.
  factory QueueStatement.writeOutbox({
    required String queue,
    required List<DepartingJob> jobs,
    required Duration delay,
  }) => QueueStatement._of(
    (arguments) {
      arguments
        ..u8(2)
        ..text(queue)
        ..i64(delay.inMicroseconds);
      _writeJobs(arguments: arguments, jobs: jobs);
    },
  );

  /// The statement that cancels the job [id] of [queue] in the outbox,
  /// answering a row when it did.
  factory QueueStatement.cancelOutbox({required String queue, required String id}) => QueueStatement._of(
    (arguments) => arguments
      ..u8(3)
      ..text(queue)
      ..text(id),
  );

  factory QueueStatement._of(void Function(KitWriter arguments) write) {
    final answer = kitCall(op: _Op.statement, write: write);
    if (answer.u8() != 0) {
      final message = answer.text();
      answer.end();
      throw FormatException(message);
    }
    final sql = answer.text();
    final parameters = _readParameters(answer);
    answer.end();
    return QueueStatement._(sql: sql, parameters: parameters);
  }
}

/// Why [key] is no key of a gate, or `null` when it is one: 1 to 200
/// UTF-16 code units without a NUL character.
///
/// ```dart
/// queueGateKeyRefusal('account 7'); // null
/// queueGateKeyRefusal(''); // 'must be 1 to 200 characters'
/// ```
String? queueGateKeyRefusal(String key) {
  final answer = kitCall(op: _Op.gateKey, write: (arguments) => arguments.text(key));
  final refusal = answer.optionalText();
  answer.end();
  return refusal;
}

/// Where a drain stands after a round: whether it [isOver], and what it
/// [handled] then.
final class QueueDrainStep {
  /// Whether the drain stops after this round.
  final bool isOver;

  /// How many messages it handled.
  final int handled;

  const QueueDrainStep._({required this.isOver, required this.handled});
}

/// Where a drain stands after [round], from 0, in which [received]
/// messages came, from [handled] before it: a drain stops once a round
/// receives nothing, or after a thousand rounds.
///
/// ```dart
/// final step = queueDrainNext(round: 0, handled: 0, received: 3); // not over, 3 handled
/// ```
QueueDrainStep queueDrainNext({required int round, required int handled, required int received}) {
  final answer = kitCall(
    op: _Op.drainNext,
    write: (arguments) => arguments
      ..u32(round)
      ..u64(handled)
      ..u64(received),
  );
  final step = QueueDrainStep._(isOver: answer.boolean(), handled: answer.u64());
  answer.end();
  return step;
}

/// How many dead jobs a call takes: the [count], or the [refusal] of the
/// count asked for.
final class QueueDeadTake {
  /// The count, `null` when it is refused.
  final int? count;

  /// Why the count asked for is refused, `null` when it is not.
  final String? refusal;

  const QueueDeadTake._({this.count, this.refusal});
}

/// How many dead jobs a call asking for [max] takes, all it may when
/// [max] is `null`: 1 to `queue.dead_max_take`.
///
/// ```dart
/// queueDeadTake(null).count; // 10
/// queueDeadTake(11).refusal; // 'must be from 1 to 10'
/// ```
QueueDeadTake queueDeadTake(int? max) {
  final answer = kitCall(
    op: _Op.deadTake,
    write: (arguments) {
      arguments.u8(max == null ? 0 : 1);
      if (max != null) arguments.i64(max);
    },
  );
  final take = answer.u8() == 0 ? QueueDeadTake._(count: answer.i64()) : QueueDeadTake._(refusal: answer.text());
  answer.end();
  return take;
}

/// What a sweep does with a batch: whether the host [acts] on each job,
/// and whether it takes another batch, [isMore].
final class DeadSweepVerdict {
  /// For each job of the batch, whether the host acts on it.
  final List<bool> acts;

  /// Whether the host takes another batch.
  final bool isMore;

  const DeadSweepVerdict._({required this.acts, required this.isMore});
}

/// The dead jobs one call took so far: each new job is handed on once,
/// known by its id or by its body, and no batch is taken after one in
/// which a job came back.
///
/// ```dart
/// final sweep = DeadSweep();
/// final verdict = sweep.next(['job-1', 'job-2']);
/// sweep.close();
/// ```
final class DeadSweep {
  final int _handle;

  /// A sweep that took nothing yet.
  DeadSweep() : _handle = _open();

  static int _open() {
    final answer = kitCall(op: _Op.sweepOpen, write: (_) {});
    final handle = answer.u64();
    answer.end();
    return handle;
  }

  /// What to do with the batch of jobs known by [keys].
  DeadSweepVerdict next(List<String> keys) {
    final answer = kitCall(
      op: _Op.sweepNext,
      write: (arguments) => arguments
        ..u64(_handle)
        ..texts(keys),
    );
    final acts = [for (var left = answer.u32(); left > 0; left--) answer.boolean()];
    final verdict = DeadSweepVerdict._(acts: acts, isMore: answer.boolean());
    answer.end();
    return verdict;
  }

  /// Lets go of the sweep.
  void close() => kitCall(op: _Op.sweepClose, write: (arguments) => arguments.u64(_handle)).end();
}

/// How a line of the delayed jobs or of the outbox is written.
enum QueueSendingLevel {
  /// Something worth knowing.
  info,

  /// Something that went wrong and will be tried again.
  warning,

  /// Something that went wrong for good.
  error,

  /// A failure, written by what [QueueSendingLine.error] is: a warning with
  /// its text as `reason` for an exception, an error with its trace for
  /// anything else.
  failure,
}

/// A line the engine asks the host to log.
final class QueueSendingLine {
  /// The scope of the logger, such as `queue` or `database`.
  final String scope;

  /// How it is written.
  final QueueSendingLevel level;

  /// What happened.
  final String message;

  /// What it carries, in order.
  final Map<String, Object?> fields;

  /// The error of a failure.
  final Object? error;

  /// The trace of [error].
  final StackTrace? stackTrace;

  /// The line [message] of [scope], written as [level], carrying [fields],
  /// and for a failure its [error] and [stackTrace].
  const QueueSendingLine({
    required this.scope,
    required this.level,
    required this.message,
    required this.fields,
    this.error,
    this.stackTrace,
  });
}

/// What the host does for the delayed jobs and the outbox: its broker, the
/// locks of its unique jobs and, for queues opened without a database, the
/// sorted set of Valkey.
///
/// An error a step throws stays with the binding, which throws it back
/// from [QueueSendingHandle.promote] or [QueueSendingHandle.relay] when the
/// turn fails on it, and hands it to [log] with the line of a failure.
abstract interface class QueueSendingHost {
  /// The session of the database the statements run on; throws when no
  /// database is open.
  PostgresReactionSession session();

  /// Publishes [body] to [queue].
  Future<void> publish({required String queue, required String body});

  /// Takes the lock [key] for [token] for [hold], or keeps it when [token]
  /// holds it already, and answers whether it holds it.
  Future<bool> lock({required String key, required String token, required Duration hold});

  /// Frees the lock [key] while [token] holds it.
  Future<void> unlock({required String key, required String token});

  /// Leases up to [turn] due members of the sorted set for [lease].
  Future<List<String>> claim({required int turn, required Duration lease});

  /// Removes each of [members] with the entry of the identifier of the same
  /// place in [ids].
  Future<void> remove({required List<String> members, required List<String> ids});

  /// Parks [body], the job [id], for [queue] in the sorted set for [delay].
  Future<void> park({required String queue, required String body, required String id, required Duration delay});

  /// Parks [body], the job [id], for [queue] for [quiet] in place of the job
  /// of [key] still waiting, its pointer kept [quiet] and [lease] more.
  Future<void> debounce({
    required String queue,
    required String key,
    required String body,
    required String id,
    required Duration quiet,
    required Duration lease,
  });

  /// Logs [line].
  void log(QueueSendingLine line);
}

/// The delayed jobs and the outbox of the queues of an instance, whose
/// turns and loops run in the engine.
///
/// ```dart
/// final sending = await QueueSendingHandle.initialize(host, isDurable: true, prefix: '', turnTimeout: const Duration(seconds: 30));
/// await sending.promote(); // publishes the due delayed jobs
/// sending.start(isOutbox: true); // relays the outbox every half second
/// ```
final class QueueSendingHandle {
  /// The handle in the engine.
  final int _handle;

  /// The host.
  final QueueSendingHost _host;

  /// The lane the host serves.
  late final ServiceLane _lane;

  /// The errors the steps threw, by token, with their traces, until the
  /// engine lets go of them.
  final Map<int, _Thrown> _errors = {};

  /// The token of the next error.
  int _next = 0;

  /// Whether [dispose] ran.
  bool _isDisposed = false;

  QueueSendingHandle._({required this._handle, required int lane, required this._host}) {
    _lane = ServiceMailbox.serve(lane, _serve);
  }

  /// The delayed jobs and the outbox served by [host], ready: in
  /// `__queue_delayed__` when [isDurable], in the sorted set of the host
  /// otherwise, with the keys of [prefix], a turn of the outbox sending for
  /// at most [turnTimeout].
  static Future<QueueSendingHandle> initialize({
    required QueueSendingHost host,
    required bool isDurable,
    required String prefix,
    required Duration turnTimeout,
  }) async {
    final initialized = kitCall(
      op: _Op.initialize,
      write: (arguments) => arguments
        ..u8(isDurable ? 1 : 0)
        ..text(prefix)
        ..i64(turnTimeout.inMilliseconds),
    );
    final handle = initialized.u64();
    final lane = initialized.u32();
    initialized.end();
    return QueueSendingHandle._(handle: handle, lane: lane, host: host);
  }

  /// Whether [dispose] ran.
  bool get isDisposed => _isDisposed;

  /// Publishes the due delayed jobs, and answers how many were published;
  /// throws what made the turn fail.
  Future<int> promote() => _turn(_Op.promote);

  /// Relays the committed jobs of the outbox, and answers how many left
  /// it; throws what made the turn fail, such as the first job that failed
  /// to leave when none left.
  Future<int> relay() => _turn(_Op.relay);

  /// Starts the loop of the outbox, or of the delayed jobs, unless it runs.
  void start(bool isOutbox) => unawaited(_call(op: _Op.start, isOutbox: isOutbox));

  /// Stops the loop of the outbox, or of the delayed jobs, once its turn is
  /// over.
  Future<void> stop(bool isOutbox) => _call(op: _Op.stop, isOutbox: isOutbox);

  /// Lets go of the handle and of the lane; the loops must be stopped.
  /// Does nothing the second time.
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _lane.leave();
    kitCall(op: _Op.dispose, write: (arguments) => arguments.u64(_handle)).end();
    _errors.clear();
  }

  Future<void> _call({required int op, required bool isOutbox}) async {
    final answer = await ServiceMailbox.call(
      op,
      (arguments) => arguments
        ..u64(_handle)
        ..u8(isOutbox ? 1 : 0),
    );
    answer
      ..u8()
      ..end();
  }

  Future<int> _turn(int op) async {
    final answer = await ServiceMailbox.call(op, (arguments) => arguments.u64(_handle));
    if (answer.u8() == 0) {
      final count = answer.u64();
      answer.end();
      return count;
    }
    final thrown = _cause(reader: answer, isTaken: true);
    Error.throwWithStackTrace(thrown.error, thrown.stackTrace);
  }

  /// The error and trace of the cause [reader] holds, taken out of the
  /// errors kept when [isTaken].
  _Thrown _cause({required KitReader reader, required bool isTaken}) {
    switch (reader.u8()) {
      case 0:
        final token = reader.u32();
        final text = reader.text();
        final kept = isTaken ? _errors.remove(token) : _errors[token];
        return kept ?? _Thrown(error: StateError(text), stackTrace: StackTrace.current);
      case 1:
        return _Thrown(error: postgresFailureOf(reader.bytes()), stackTrace: StackTrace.current);
      case 2:
        return _Thrown(error: FormatException(reader.text()), stackTrace: StackTrace.current);
      default:
        return _Thrown(
          error: TimeoutException('Future not completed', Duration(microseconds: reader.i64())),
          stackTrace: StackTrace.current,
        );
    }
  }

  Future<List<int>> _serve(ServiceTask task) async {
    final reader = KitReader(task.payload);
    final answer = KitWriter();
    final kind = reader.u8();
    if (kind == 8) {
      _host.log(_line(reader));
      return (answer..u8(0)).finish();
    }
    if (kind == 9) {
      for (var left = reader.u32(); left > 0; left--) {
        _errors.remove(reader.u32());
      }
      return (answer..u8(0)).finish();
    }
    try {
      switch (kind) {
        case 0:
          final session = _host.session();
          answer.u8(0);
          session.writeTo(answer);
        case 1:
          await _host.publish(queue: reader.text(), body: reader.text());
          answer.u8(0);
        case 2:
          final isHeld = await _host.lock(
            key: reader.text(),
            token: reader.text(),
            hold: Duration(milliseconds: reader.i64()),
          );
          answer
            ..u8(0)
            ..u8(isHeld ? 1 : 0);
        case 3:
          await _host.unlock(key: reader.text(), token: reader.text());
          answer.u8(0);
        case 4:
          final members = await _host.claim(
            turn: reader.u32(),
            lease: Duration(milliseconds: reader.i64()),
          );
          answer
            ..u8(0)
            ..u32(members.length);
          for (final member in members) {
            answer.text(member);
          }
        case 5:
          final members = <String>[];
          final ids = <String>[];
          for (var left = reader.u32(); left > 0; left--) {
            members.add(reader.text());
            ids.add(reader.text());
          }
          await _host.remove(members: members, ids: ids);
          answer.u8(0);
        case 6:
          await _host.park(
            queue: reader.text(),
            body: reader.text(),
            id: reader.text(),
            delay: Duration(milliseconds: reader.i64()),
          );
          answer.u8(0);
        default:
          await _host.debounce(
            queue: reader.text(),
            key: reader.text(),
            body: reader.text(),
            id: reader.text(),
            quiet: Duration(milliseconds: reader.i64()),
            lease: Duration(milliseconds: reader.i64()),
          );
          answer.u8(0);
      }
      return answer.finish();
    } on Object catch (error, stackTrace) {
      final token = ++_next;
      _errors[token] = _Thrown(error: error, stackTrace: stackTrace);
      return (KitWriter()
            ..u8(1)
            ..u32(token)
            ..text('$error'))
          .finish();
    }
  }

  /// The line [reader] holds.
  QueueSendingLine _line(KitReader reader) {
    final scope = reader.text();
    final level = reader.u8();
    final thrown = level == 4 ? _cause(reader: reader, isTaken: false) : null;
    final message = reader.text();
    final fields = <String, Object?>{
      for (var left = reader.u32(); left > 0; left--)
        reader.text(): switch (reader.u8()) {
          0 => null,
          1 => reader.i64(),
          2 => reader.f64(),
          _ => reader.text(),
        },
    };
    return QueueSendingLine(
      scope: scope,
      level: QueueSendingLevel.values[level - 1],
      message: message,
      fields: fields,
      error: thrown?.error,
      stackTrace: thrown?.stackTrace,
    );
  }
}

/// An error a step threw, with its trace.
final class _Thrown {
  /// The error.
  final Object error;

  /// Where it was thrown.
  final StackTrace stackTrace;

  /// The error [error], thrown at [stackTrace].
  const _Thrown({required this.error, required this.stackTrace});
}
