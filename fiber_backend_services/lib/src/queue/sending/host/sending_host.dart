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

import 'package:fiber_backend_services/src/cache/drivers/valkey_cache_store.dart';
import 'package:fiber_backend_services/src/clients/valkey/valkey.dart';
import 'package:fiber_backend_services/src/database/database.dart';
import 'package:fiber_backend_services/src/database/initialized_pools.dart';
import 'package:fiber_backend_services/src/diagnostics/logging/logger.dart';
import 'package:fiber_backend_services/src/engine/services.dart'
    show
        DelayedDone,
        PostgresReactionSession,
        QueueDepartureHost,
        QueueSendingHost,
        QueueSendingLevel,
        QueueSendingLine,
        ValkeyDelayedSet;
import 'package:fiber_backend_services/src/queue/brokers/broker.dart';
import 'package:fiber_backend_services/src/support/failure_log.dart';
import 'package:meta/meta.dart';

/// What the engine asks of the services while it publishes the delayed
/// jobs, relays the outbox and plans the jobs of a push: the broker, the
/// locks of the unique jobs, the sorted set of Valkey, the statements of
/// the delayed jobs, and the lines to log.
///
/// The engine decides every turn, every wait and every line; this only
/// does what only the services can do. `PostgresDelayedJobs`,
/// `ValkeyDelayedJobs`, `QueueOutbox` and `Departure` each build one for
/// their `QueueSendingHandle`. A job parked or debounced in Postgres never
/// reaches the host: the engine writes it on the session.
///
/// ```dart
/// final host = SendingHost(broker: broker, set: delayedSet);
/// final sending = QueueSendingHandle(host, isDurable: false, prefix: '', turnTimeout: QueueOutbox.defaultTurnTimeout);
/// ```
@internal
final class SendingHost implements QueueSendingHost, QueueDepartureHost {
  /// The broker a job is published to.
  final Broker _broker;

  /// The sorted set of Valkey the delayed jobs wait in.
  final ValkeyDelayedSet? _set;

  /// The host publishing to [_broker], and parking in, debouncing in and
  /// claiming from `set` when given.
  SendingHost({required this._broker, this._set});

  @override
  PostgresReactionSession session() => InitializedPools.require().engineSession;

  @override
  Future<void> publish({required String queue, required String body}) => _broker.publish(queue: queue, body: body);

  @override
  Future<bool> lock({required String key, required String token, required Duration hold}) =>
      ValkeyCacheStore(client: Valkey.client).claimOrKeep(key: key, token: token, hold: hold);

  @override
  Future<void> unlock({required String key, required String token}) =>
      ValkeyCacheStore(client: Valkey.client).release(key: key, token: token);

  @override
  Future<List<String>> claim({required int turn, required Duration lease}) => _set!.claim(turn: turn, lease: lease);

  @override
  Future<void> remove({required List<String> members, required List<String> ids}) => _set!.remove([
    for (var index = 0; index < members.length; index++) DelayedDone(member: members[index], id: ids[index]),
  ]);

  @override
  Future<void> park({required String queue, required String body, required String id, required Duration delay}) =>
      _set!.park(queue: queue, body: body, id: id, delay: delay);

  @override
  Future<void> debounce({
    required String queue,
    required String key,
    required String body,
    required String id,
    required Duration quiet,
    required Duration lease,
  }) => _set!.debounce(queue: queue, debounceKey: key, body: body, id: id, quiet: quiet, lease: lease);

  @override
  Future<void> execute({required String sql, required List<Object> parameters}) async =>
      Postgres.internalSql(sql: sql, parameters: parameters);

  @override
  void log(QueueSendingLine line) {
    final log = Logger(line.scope);
    switch (line.level) {
      case QueueSendingLevel.info:
        log.info(message: line.message, fields: line.fields);
      case QueueSendingLevel.warning:
        log.warning(message: line.message, fields: line.fields);
      case QueueSendingLevel.error:
        log.error(message: line.message, fields: line.fields);
      case QueueSendingLevel.failure:
        log.failure(line.message, line.fields, line.error!, line.stackTrace ?? StackTrace.current);
    }
  }
}
