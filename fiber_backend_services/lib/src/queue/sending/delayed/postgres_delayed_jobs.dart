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

import 'package:fiber_backend_services/src/database/database.dart';
import 'package:fiber_backend_services/src/engine/services.dart' show QueueSendingHandle, QueueStatement;
import 'package:fiber_backend_services/src/environment/policy.dart';
import 'package:fiber_backend_services/src/queue/brokers/broker.dart';
import 'package:fiber_backend_services/src/queue/sending/delayed/delayed_jobs.dart';
import 'package:fiber_backend_services/src/queue/sending/host/sending_host.dart';

/// The jobs waiting for their time in `__queue_delayed__`, so that they
/// leave with the data.
///
/// A job pushed with a delay of thirty days, a retry in ten minutes, a
/// debounce: each is work the business counts on, and a Valkey that
/// restarts without persistence, or a move to another host by a dump of
/// the database, would lose it if it waited in Valkey. Written here, it
/// waits in the database, and the broker only ever carries a job that is
/// due. A restored dump needs nothing to arm its jobs again: the loop of
/// the new server reads the table, and publishes what is due.
///
/// Each job is one row, due at `due_at`, read on the clock of Postgres so
/// that instances whose clocks drift agree on what is due. The engine runs
/// [promote] every half second on each instance:
///
/// - the due rows are leased by one statement, `FOR UPDATE SKIP LOCKED`
///   with their `due_at` pushed by `DelayedJobs.lease`, so two instances
///   never publish the same row together, and no row stays locked while
///   the broker answers;
/// - each row is published, then deleted only while it still carries the
///   job it published: a debounce that replaced it meanwhile keeps its own;
/// - an instance that dies between the publishing and the delete leaves
///   the row to be published again once the lease runs out, a duplicate
///   rather than a loss; the queues promise at least once anyway;
/// - a row that fails to publish counts one more failure and waits thirty
///   seconds doubled at each up to an hour, so that a broker that refuses
///   it is not asked again every thirty seconds, and from its
///   [maxFailures]th failure on, one more buries it in the dead-letter
///   queue of its queue.
///
/// A job parked inside a transaction, the relay of the outbox for one,
/// is written in that transaction: the outbox row and this one change
/// hands together, exactly once.
///
/// `QueueRuntime.initialize` builds one when the queues open with a database,
/// which `Services.initialize()` always opens.
///
/// ```dart
/// final delayed = await PostgresDelayedJobs.initialize(broker);
/// await delayed.park(queue: 'reminders', body: body, delay: const Duration(days: 30));
/// await delayed.promote(); // 0 until the thirty days have passed
/// ```
final class PostgresDelayedJobs implements DelayedJobs {
  /// The turns and the loop of the engine.
  final QueueSendingHandle _handle;

  PostgresDelayedJobs._(this._handle);

  /// Jobs waiting in `__queue_delayed__`, published to [broker].
  static Future<PostgresDelayedJobs> initialize(Broker broker) async => PostgresDelayedJobs._(
    await QueueSendingHandle.initialize(
      host: SendingHost(broker: broker),
      isDurable: true,
      prefix: '',
      turnTimeout: Duration.zero,
    ),
  );

  /// How many times a job fails to publish before its next failure buries
  /// it in the dead-letter queue of its queue, ten.
  ///
  /// With thirty seconds doubled between two tries, the failure that buries
  /// a job comes about four hours after its first, and an outage of the
  /// broker that long keeps the job anyway, since the dead-letter queue
  /// refuses it as well.
  static int get maxFailures => Policy.count('queue.delayed_max_failures');

  /// Writes [body] for [queue], due after [delay] on the clock of Postgres,
  /// in the transaction of the current zone when there is one.
  ///
  /// The delay counts from this statement, `clock_timestamp()`, rather
  /// than from the start of the transaction, `now()`: the relay of the
  /// outbox parks inside a turn that may last thirty seconds.
  @override
  Future<void> park({required String queue, required String body, required Duration delay}) async {
    final statement = QueueStatement.park(queue: queue, body: body, delay: delay);
    await Postgres.internalSql(sql: statement.sql, parameters: statement.parameters);
  }

  @override
  Future<bool> cancel(String id) async {
    final statement = QueueStatement.cancelDelayed(id);
    final rows = await Postgres.internalSql(sql: statement.sql, parameters: statement.parameters);
    return rows.isNotEmpty;
  }

  /// Publishes the due jobs, and answers how many were published.
  ///
  /// A turn leases up to a hundred due rows, publishes them sixteen at a
  /// time, and deletes those published in one statement. A row that fails
  /// to publish counts one more failure and waits longer, and one that
  /// already failed [maxFailures] times is buried instead, when the
  /// dead-letter queue takes it. A full turn is followed by another at
  /// once. It runs on the pool of the database, outside any transaction of
  /// the caller.
  @override
  Future<int> promote() => _handle.promote();

  @override
  void start() => _handle.start(false);

  @override
  Future<void> stop() => _handle.stop(false);

  @override
  void dispose() => _handle.dispose();
}
