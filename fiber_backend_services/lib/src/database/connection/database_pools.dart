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

import 'package:fiber_backend_services/src/database/connection/database_session.dart';
import 'package:fiber_backend_services/src/database/connection/database_url.dart';
import 'package:fiber_backend_services/src/engine/services.dart'
    show PostgresReactionSession, PostgresSetting, followDatabaseHealth;

/// The settings a transaction sets with `SET LOCAL`, as pairs of name and
/// value.
typedef LocalSettings = List<PostgresSetting>;

/// The connection pools of a database, connected together and disposed of
/// together.
///
/// A server talks to Postgres through up to three pools: the main one of
/// `DATABASE_URL`, the read replica of `DATABASE_READ_URL`, and the direct
/// connection of `DATABASE_DIRECT_URL` that keeps its session behind a
/// pooler in transaction mode. They only make sense together, so they live
/// in one value that is either fully connected or absent, rather than in
/// fields that could be half set.
///
/// ```dart
/// final pools = await DatabasePools.initialize(DatabaseUrl.parse(url));
/// final read = pools.forRead(fromReplica: true);
/// await read.pool.execute('SELECT 1');
/// await pools.dispose();
/// ```
final class DatabasePools {
  /// The pool every query runs on.
  final DatabasePool main;

  /// The pool on `DATABASE_DIRECT_URL`, null when [main] reaches Postgres
  /// itself.
  final DatabasePool? direct;

  /// The time from which a statement writes a `slow query` warning, the
  /// `slow_query_ms` of `DATABASE_URL`.
  final Duration slowQuery;

  /// The pool on the read replica, null when there is none.
  final DatabasePool? _replica;

  /// The settings of `DATABASE_URL` each transaction sets; empty when
  /// [main] keeps them on its connections.
  final LocalSettings _mainSettings;

  /// The settings of `DATABASE_READ_URL` set the same way on the replica.
  final LocalSettings _replicaSettings;
  bool _isDisposed = false;

  /// The pools already connected.
  DatabasePools._({
    required this.main,
    required this.slowQuery,
    required this._mainSettings,
    this._replica,
    this._replicaSettings = const [],
    this.direct,
  });

  /// The pools on [address], and on [direct] and [replica] when given, each
  /// connected and checked with `SELECT 1`, ready to use.
  ///
  /// When one does not answer, those already connected are closed and a
  /// [StateError] names the hosts of the address that did not answer.
  /// The main pool is the one the readiness probe of the engine checks
  /// with `SELECT 1` once it answered.
  static Future<DatabasePools> initialize({
    required DatabaseUrl address,
    DatabaseUrl? direct,
    DatabaseUrl? replica,
  }) async {
    final opened = <DatabasePool>[];
    try {
      for (final each in [address, ?direct, ?replica]) {
        opened.add(await _answering(each));
      }
    } on Object {
      for (final pool in opened) {
        pool.dispose();
      }
      rethrow;
    }
    followDatabaseHealth(opened.first.engine);
    return DatabasePools._(
      main: opened.first,
      direct: direct == null ? null : opened[1],
      replica: replica == null ? null : opened.last,
      mainSettings: address.localSettings,
      replicaSettings: replica?.localSettings ?? const [],
      slowQuery: address.slowQuery,
    );
  }

  /// The pool whose connections keep their session: [direct] behind a
  /// pooler in transaction mode, [main] otherwise.
  DatabasePool get sessionPool => direct ?? main;

  /// The settings each transaction on [main] sets.
  LocalSettings get mainSettings => _mainSettings;

  /// The pool, the settings and the threshold of slow statements of the
  /// statements the engine runs for itself on [main]: the outbox of the
  /// reactions, the delayed jobs and the outbox of the queues.
  PostgresReactionSession get engineSession => PostgresReactionSession(
    pool: main.engine,
    settings: _mainSettings,
    slowQuery: slowQuery,
  );

  /// The pool a read outside any transaction runs on, with the settings it
  /// sets: the replica when [isFromReplica] and there is one, [main]
  /// otherwise.
  ReadPool forRead(bool isFromReplica) => switch (_replica) {
    final replica? when isFromReplica => ReadPool(pool: replica, settings: _replicaSettings),
    _ => ReadPool(pool: main, settings: _mainSettings),
  };

  /// Whether [dispose] closed these pools.
  bool get isDisposed => _isDisposed;

  /// Closes every pool, letting the queries in flight finish; does nothing
  /// the second time.
  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    main.dispose();
    _replica?.dispose();
    direct?.dispose();
  }

  /// A pool on [address] that answered `SELECT 1`.
  static Future<DatabasePool> _answering(DatabaseUrl address) async {
    final pool = DatabasePool(await address.createPool());
    try {
      await pool.execute(sql: 'SELECT 1');
    } on Object catch (error) {
      pool.dispose();
      throw StateError(
        'The database at ${address.hosts} did not answer: $error',
      );
    }
    return pool;
  }
}

/// The pool a read outside any transaction runs on, and the settings it
/// sets there, as `InitializedPools.forRead` picks them.
final class ReadPool {
  /// The pool the read runs on.
  final DatabasePool pool;

  /// The settings the read sets.
  final LocalSettings settings;

  /// The read on [pool], under [settings].
  const ReadPool({required this.pool, required this.settings});
}
