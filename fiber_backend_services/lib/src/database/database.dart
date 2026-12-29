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

import 'package:fiber_backend_services/src/database/connection/database_pools.dart';
import 'package:fiber_backend_services/src/database/connection/database_session.dart';
import 'package:fiber_backend_services/src/database/connection/transaction.dart';
import 'package:fiber_backend_services/src/database/database_addresses.dart';
import 'package:fiber_backend_services/src/database/database_statements.dart';
import 'package:fiber_backend_services/src/database/errors/schema_mismatch_error.dart';
import 'package:fiber_backend_services/src/database/evolution/migrations/migrations.dart';
import 'package:fiber_backend_services/src/database/evolution/migrations/migrator.dart';
import 'package:fiber_backend_services/src/database/evolution/verification/verification.dart';
import 'package:fiber_backend_services/src/database/initialized_pools.dart';
import 'package:fiber_backend_services/src/database/protection/audit/audit_entry.dart';
import 'package:fiber_backend_services/src/database/protection/audit/audit_history.dart';
import 'package:fiber_backend_services/src/database/protection/encryption/column_keys.dart';
import 'package:fiber_backend_services/src/database/protection/encryption/search_key.dart';
import 'package:fiber_backend_services/src/database/protection/owner/owner_export.dart';
import 'package:fiber_backend_services/src/database/protection/owner/row_scope.dart';
import 'package:fiber_backend_services/src/database/reaction/change_backlog.dart';
import 'package:fiber_backend_services/src/database/reaction/reactions.dart';
import 'package:fiber_backend_services/src/database/retention/expiry_purge.dart';
import 'package:fiber_backend_services/src/database/sql/raw/row.dart';
import 'package:fiber_backend_services/src/database/sql/sql_identifier.dart';
import 'package:fiber_backend_services/src/diagnostics/logging/logger.dart';
import 'package:fiber_backend_services/src/engine/kit.dart'
    show TableSchema, postgresEstimatedRowsSql, postgresRefreshSql, serializableRetry, sqlVerb;
import 'package:fiber_backend_services/src/engine/services.dart';
import 'package:fiber_backend_services/src/types/errors/programming_error.dart';
import 'package:fiber_backend_services/src/types/scope/system.dart';
import 'package:fiber_observable/fiber_observable.dart';
import 'package:meta/meta.dart';

/// The logger of the package, whose lines carry the scope `database`.
const Logger _log = Logger('database');

/// The connection to Postgres, initialized once per isolate of the server.
///
/// Every table, migration, transaction and job of the server goes through
/// one pool, configured once from `DATABASE_URL`. Kept static, it is
/// reached from any function without being handed down, and a transaction
/// follows the zone instead of a session passed by hand, so no query can be
/// left out of it. Postgres is Postgres on every target, a container on a
/// VPS, Cloud SQL or RDS: only the address changes.
///
/// [initialize] connects and checks that Postgres answers. The static [migrate]
/// applies the migrations and refuses to start on a schema the models cannot
/// use. [transaction] and [serializable] run a body in a transaction. The
/// members that take a [System] step past the owner filter and write a line
/// to the journal. A member that reaches Postgres throws a
/// [NotInitializedError] before [initialize].
///
/// It is internal to scribe: a project reaches the same members through
/// `DatabaseCapability`, and its tables through the `Database` class that
/// the generator of `scribe_cli` writes in its `lib/gen/capabilities/database.dart`.
///
/// The `Services.initialize()` initializes it before the services of the
/// project, migrates once the migrations are registered, then starts the
/// delivery of the reactions:
///
/// ```dart
/// await Postgres.initialize(environment.get<String>('DATABASE_URL'));
/// await Postgres.migrate();
/// Postgres.start();
/// ```
abstract final class Postgres {
  /// Whether [initialize] completed and [dispose] has not run since.
  static final ObservableBoolean _isInitialized = ObservableBoolean();

  /// The session queries run on, the transaction of the current zone or the
  /// pool, as [DatabaseStatements.session] says.
  ///
  /// The server of this package (`server.dart`) reads it; a project does not.
  static DatabaseSession get session => DatabaseStatements.session;

  /// Runs [statement], the SQL [sql] on [table] or raw when null, and
  /// accounts for its time, as [DatabaseStatements.measured] says.
  @internal
  static Future<R> measured<R>({
    required String? table,
    required String sql,
    required Future<R> Function() statement,
  }) => DatabaseStatements.measured(table: table, sql: sql, statement: statement);

  /// Removes the rows past their `expires`, and the changes of the history
  /// past the `keep` of their `audited`, of every table registered with the
  /// migrations, and answers how many of each it removed.
  ///
  /// A row kept past its use is a cost and, when it names a person, a breach
  /// of the GDPR, and nothing removes it unless something runs.
  ///
  /// Each table is removed [batchSize] rows at a time, each batch in a
  /// transaction of its own, so that a large backlog never holds a lock for
  /// long. The removal runs past the owner filter, proved by [system] and
  /// journaled. The answer is keyed by table, and by `__audit__:<table>` for
  /// a history.
  ///
  /// A cron of the project runs it every hour:
  ///
  /// ```dart
  /// final databaseRetention = CronClientBuilder('database-retention')
  ///   ..schedule(Schedule.every(const Duration(hours: 1)))
  ///   ..run((run) => DatabaseCapability.purgeExpired(system: run.system));
  /// ```
  static Future<Map<String, int>> purgeExpired({required System system, int batchSize = 1000}) async {
    recordBypass(system: system, table: null, sql: 'DELETE purgeExpired');
    return purgeExpiredRows(batchSize);
  }

  /// The number of rows of the table of [schema] as Postgres last counted
  /// them, read from its statistics and not from the rows.
  ///
  /// A count of a large table reads every row; this one costs nothing and
  /// is close after the last `ANALYZE`, which autovacuum runs on its own.
  /// It counts the rows of every owner, so it is read past the owner
  /// filter, proved by [system]; -1 before the table was ever analyzed.
  static Future<int> estimatedRows({required System system, required TableSchema schema}) async {
    recordBypass(system: system, table: schema.name, sql: 'SELECT reltuples');
    final answer = await plain(
      sql: postgresEstimatedRowsSql,
      parameters: [SqlIdentifier.quote(schema.name)],
      types: const [PostgresTypes.text],
    );
    return answer.single[0]! as int;
  }

  /// Computes the materialized view [view] again from its query, and
  /// answers when its new rows are in.
  ///
  /// A view with a key refreshes `CONCURRENTLY`, through the unique index
  /// of its key, so that reads go on meanwhile; one without locks its reads
  /// until it is done. It runs past the owner filter, proved by [system],
  /// since the view holds the rows of every owner.
  ///
  /// Throws a [StateError] when [view] is not a materialized view.
  static Future<void> refresh({required System system, required TableSchema view}) async {
    if (!(view.view?.isMaterialized ?? false)) {
      throw StateError('${view.name} is not a materialized view.');
    }
    final sql = postgresRefreshSql(view: view.name, isConcurrent: view.primaryKey.isNotEmpty);
    recordBypass(system: system, table: view.name, sql: sql);
    await execute(sql: sql, parameters: const [], scope: RowScope.system());
  }

  /// The last [limit] changes of the row of [table] whose key is [key],
  /// newest first; empty for a table that is not audited.
  ///
  /// The history holds the changes of every owner, so it is read past the
  /// owner filter, proved by [system], and journaled as a bypass.
  static Future<List<AuditEntry>> history({
    required System system,
    required String table,
    required Object key,
    int limit = 1000,
  }) async {
    recordBypass(system: system, table: table, sql: 'SELECT history');
    return readHistory(table: table, key: key, limit: limit);
  }

  /// Writes to the journal that [system] stepped past the owner filter, on
  /// [table] or through raw SQL when null, as
  /// [DatabaseStatements.recordBypass] says.
  @internal
  static void recordBypass({required System system, required String? table, required String sql}) =>
      DatabaseStatements.recordBypass(system: system, table: table, sql: sql);

  /// Runs [sql] with [parameters] under the row-level security [scope], as
  /// [DatabaseStatements.execute] says.
  @internal
  static Future<PostgresAnswer> execute({
    required String sql,
    required List<Object?> parameters,
    required RowScope scope,
    List<int> types = const [],
    bool isFromReplica = false,
    bool isTrusted = true,
  }) => DatabaseStatements.execute(
    sql,
    parameters,
    scope: scope,
    types: types,
    isFromReplica: isFromReplica,
    isTrusted: isTrusted,
  );

  /// Runs [sql] with [parameters] on a table that belongs to no one, as
  /// [DatabaseStatements.plain] says.
  @internal
  static Future<PostgresAnswer> plain({
    required String sql,
    required List<Object?> parameters,
    List<int> types = const [],
    bool isFromReplica = false,
  }) => DatabaseStatements.plain(sql, parameters, types: types, isFromReplica: isFromReplica);

  /// Starts delivering the reactions to the changes of the tables, which
  /// [migrate] has installed by then.
  ///
  /// `Services.initialize()` calls it once the database is migrated, before
  /// it listens.
  static void start() => Reactions.start();

  /// Connects the pool to the database at [url], and checks that it answers.
  ///
  /// Every pool is connected and checked before any is used: when one does
  /// not answer, those already connected are closed and the database stays
  /// as it was. Once all answer, the pools of a previous [initialize] are
  /// closed, as [dispose] does, and the probes registered then are replaced,
  /// so that a second call never leaves a probe asking a closed pool.
  ///
  /// [certificateAuthority], the PEM of `DATABASE_CA_CERT`, is the only
  /// authority trusted for the certificate of the database, as Cloud SQL and
  /// RDS need.
  ///
  /// [encryptionKeys], `DATABASE_ENCRYPTION_KEYS`, are the keys of the
  /// columns declared `encrypted`, read by [ColumnKeys.use].
  ///
  /// [searchKey], `DATABASE_SEARCH_KEY`, is the key of the blind indexes
  /// of the columns declared `searchable`, read by [SearchKey.use].
  ///
  /// [readUrl], `DATABASE_READ_URL`, is a read replica, which a query reads
  /// from only when it says `fromReplica()`.
  ///
  /// [sharedBy] is the number of isolates of this process that each connect
  /// to the database, among which the `pool` of each address is divided
  /// (`DatabaseUrl.parse`); a production server of several isolates passes
  /// its number of isolates.
  ///
  /// [directUrl], `DATABASE_DIRECT_URL`, reaches Postgres without the pooler
  /// that [url] names with `pooler=transaction`: the migrations, the jobs
  /// that run once and the check of the schema hold a session, which a
  /// pooler in transaction mode does not keep.
  ///
  /// Throws a [ConfigurationError] when [url] is not usable, or says
  /// `pooler=transaction` while [directUrl] is not given or names a pooler
  /// too. Throws a [StateError] when Postgres does not answer: the server
  /// does not start without its database.
  static Future<void> initialize(
    String url, {
    String? certificateAuthority,
    String? encryptionKeys,
    String? searchKey,
    String? readUrl,
    String? directUrl,
    int sharedBy = 1,
  }) async {
    ColumnKeys.use(encryptionKeys);
    SearchKey.use(searchKey);
    final addresses = DatabaseAddresses.parse(
      url: url,
      certificateAuthority: certificateAuthority,
      readUrl: readUrl,
      directUrl: directUrl,
      sharedBy: sharedBy,
    );
    final pools = await DatabasePools.initialize(
      address: addresses.main,
      direct: addresses.direct,
      replica: addresses.replica,
    );
    await dispose();
    InitializedPools.current = pools;
    await Reactions.initialize();
    _isInitialized.set(true);
    _log.info(
      message: 'initialized',
      fields: {
        'host': addresses.main.hosts,
        'database': addresses.main.database,
        'pool': addresses.main.maxConnections,
      },
    );
  }

  /// The session a read runs on, as [DatabaseStatements.readSession] says.
  ///
  /// The server of this package (`server.dart`) reads it; a project does not.
  static DatabaseSession readSession(bool isFromReplica) => DatabaseStatements.readSession(isFromReplica);

  /// Creates the tables of scribe, those of the driver itself, `database`
  /// and `trigger`, then those of each capability that registered its own,
  /// applies every registered migration not yet applied, compares the
  /// registered tables to the database, and installs the capture of each
  /// table that has reactions.
  ///
  /// Throws a [SchemaMismatchError] when a table differs from its model, so
  /// that the server does not start on a database its models cannot use.
  static Future<void> migrate() async {
    await Migrator(InitializedPools.require().sessionPool).run(
      own: ['database', 'trigger', ...Migrations.own],
      migrations: Migrations.registered,
    );
    await verify(Migrations.tables);
    await Reactions.install();
  }

  /// The changes waiting for their reaction: how many, since when, and how
  /// many failed every attempt.
  ///
  /// A backlog that grows says the reactions are slower than the writes or
  /// keep failing; a health check or a dashboard reads it:
  ///
  /// ```dart
  /// final backlog = await Postgres.changeBacklog();
  /// ```
  static Future<ChangeBacklog> changeBacklog() => Reactions.backlog();

  /// Gives every change whose reaction failed every attempt its attempts
  /// again, once the reaction is fixed, and answers how many.
  ///
  /// The outbox holds the changes of every owner, so it runs past the owner
  /// filter, proved by [system], and journaled as a bypass:
  ///
  /// ```dart
  /// await Postgres.retryFailedChanges(run.system);
  /// ```
  static Future<int> retryFailedChanges(System system) {
    recordBypass(system: system, table: '__trigger_outbox__', sql: 'UPDATE retryFailedChanges');
    return Reactions.retryFailed();
  }

  /// Compares each of [schemas] with the database, after the migrations.
  ///
  /// Throws a [SchemaMismatchError] listing every difference with the SQL
  /// that would close it: a missing table or column, another type, `NOT
  /// NULL` on one side only, another primary key, a missing foreign key, a
  /// missing enum value, a row-level security that is not the model's, and
  /// for an owned table a role that bypasses it. The server then does not
  /// start, rather than fail at the first query of a model the database
  /// cannot hold, or serve an owned table with one barrier instead of two.
  static Future<void> verify(List<TableSchema> schemas) async {
    final found = await differences(schemas);
    if (found.isNotEmpty) throw SchemaMismatchError(found);
  }

  /// Each difference [verify] would name between [schemas] and the
  /// database, `- what:` then the SQL that closes it when there is one;
  /// empty when they match.
  ///
  /// It reads, and changes nothing; `MigrationDraft` turns its answer into
  /// the text of the next migration.
  static Future<List<String>> differences(List<TableSchema> schemas) async => (await differencesOf(
    pool: InitializedPools.require().sessionPool,
    schemas: schemas,
  )).map((difference) => '$difference').toList();

  /// Whether the current zone runs inside [transaction].
  ///
  /// A package that must act only once the transaction commits, like a
  /// queue that holds its jobs until then, reads it to choose its way.
  static bool get isInTransaction => ZoneTransaction.current != null;

  /// Runs [body] in a transaction, committed when it returns and rolled back
  /// when it throws.
  ///
  /// ```dart
  /// await Postgres.transaction(() async {
  ///   await orderTable.insert(draft);
  ///   await stockTable.where((o) => o.id.eq(item)).update((o) => o.reserved(true));
  /// });
  /// ```
  ///
  /// Every query [body] runs, on a table or through [unscopedSql], and in
  /// every function it calls, takes part: none has to be handed the
  /// transaction, so none can be left out of it. A query started inside and
  /// left running after [body] completes throws a [StateError] instead of
  /// running outside.
  ///
  /// A transaction opened inside another runs under a savepoint: when its
  /// body throws, what it wrote is undone and the outer one goes on;
  /// otherwise it commits or rolls back with the outer one. Its body runs
  /// alone: a statement of the outer one run beside it throws a
  /// [StateError], since the savepoint would take it along.
  ///
  /// A write a table answers as refused, a duplicate or a missing parent,
  /// undoes itself alone and leaves the transaction usable (`WriteFailure`).
  /// When [body] throws, the transaction rolls back and the connection goes
  /// back to the pool, whatever the error. A body that sends nothing sends
  /// no `BEGIN`.
  static Future<T> transaction<T>(Future<T> Function() body) {
    final current = ZoneTransaction.current;
    if (current != null) return current.nested(body);
    return ZoneTransaction.run(
      InitializedPools.require().main,
      body,
      settings: InitializedPools.require().mainSettings,
    );
  }

  /// Runs [body] in a `SERIALIZABLE` transaction, run again when Postgres
  /// refuses it for a conflict with another transaction.
  ///
  /// ```dart
  /// await Postgres.serializable(() async {
  ///   final booked = await seatTable.where((o) => o.show.eq(show)).count();
  ///   if (booked >= capacity) throw const Refusal.conflict('sold out');
  ///   await seatTable.insert(draft);
  /// });
  /// ```
  ///
  /// Postgres then guarantees the outcome of running the transactions one
  /// after the other: two that each count the seats and each book the last
  /// one cannot both commit. The one it refuses, a serialization failure
  /// (`40001`) or a deadlock (`40P01`), runs again from the start, up to
  /// five times in all with a short random wait, as the engine decides. [body] may thus
  /// run more than once, and does nothing outside the database: a message
  /// to send goes in a queue job pushed after the transaction.
  ///
  /// Inside a serializable transaction it runs under a savepoint, as a
  /// [transaction] inside another does. Inside a transaction of another
  /// isolation it throws a [StateError], since the isolation of a
  /// transaction cannot change once it started.
  static Future<T> serializable<T>(Future<T> Function() body) async {
    final current = ZoneTransaction.current;
    if (current != null) {
      if (current.isSerializable) return current.nested(body);
      throw StateError(
        'Postgres.serializable runs inside Postgres.transaction, whose '
        'isolation cannot change: open the serializable one outside.',
      );
    }
    for (var attempt = 1; ; attempt++) {
      try {
        return await ZoneTransaction.run(
          InitializedPools.require().main,
          body,
          settings: InitializedPools.require().mainSettings,
          isSerializable: true,
        );
      } on PostgresServerError catch (error) {
        final wait = serializableRetry(code: error.code, attempt: attempt);
        if (wait == null) rethrow;
        _log.info(
          message: 'serializable transaction run again',
          fields: {'attempt': attempt, 'code': error.code},
        );
        await Future<void>.delayed(wait);
      }
    }
  }

  /// Every row that the account [ownerId] owns, table by table, for the
  /// right of a person to the data held about them.
  ///
  /// ```dart
  /// await for (final (table, row) in Postgres.exportOwner(system: system, ownerId: accountId)) {
  ///   archive.add(table, row);
  /// }
  /// ```
  ///
  /// It reads each table registered with its migrations whose rows have an
  /// owner, a thousand rows at a time in the order of the key. A secret
  /// column stays out, and an encrypted one comes out decrypted, since the
  /// person it is about receives it. The tables of a package that hold an
  /// account without an owner column, the credentials of `auth`, are the
  /// package's to export.
  static Stream<ExportedRow> exportOwner({required System system, required String ownerId}) async* {
    recordBypass(system: system, table: null, sql: 'SELECT exportOwner');
    yield* exportOwnerRows(ownerId);
  }

  /// Runs [sql], with `$1`-style [parameters], and answers its rows.
  ///
  /// It is the way out for what tables cannot say, a CTE or a window
  /// function, and runs inside the transaction of the current zone when
  /// there is one. Its name says what it costs: no owner filter is
  /// applied, neither the one of the tables nor the row-level security of
  /// Postgres, so it takes the [system] proof that the code serves no
  /// account, and the query must restrict the rows itself. Values always go
  /// in [parameters], never in [sql]. A statement that may write wakes the
  /// delivery of the reactions once it commits, since it may have changed a
  /// table they follow: anything but a read that calls no function that
  /// could write, as `engine_kit` lexes it, so `SELECT f_purge()` wakes
  /// them too.
  ///
  /// Its columns may be of any type, an enum or a composite a migration
  /// created, so the statement is described before it runs, one round trip
  /// more: the driver then learns each type before the rows arrive, where
  /// a type it does not know would otherwise hang the connection. The label
  /// of an enum reads as a [String]; a type the binding does not read comes
  /// back as a `PostgresUndecoded`.
  static Future<List<Row>> unscopedSql(
    System system,
    String sql, [
    List<Object?> parameters = const [],
  ]) async {
    recordBypass(system: system, table: null, sql: sql);
    final result = await measured(
      table: null,
      sql: sql,
      statement: () => execute(
        sql: sql,
        parameters: parameters,
        scope: RowScope.system(),
        isTrusted: false,
      ),
    );
    if (!sqlVerb(sql).isReadOnly) Reactions.written(null);
    return DatabaseStatements.rowsOf(result);
  }

  /// Runs [sql], with `$1`-style [parameters], on the tables of the server
  /// that have no row-level security, without journaling a bypass, and
  /// answers its rows, as [DatabaseStatements.internalSql] says.
  @internal
  static Future<List<Row>> internalSql({required String sql, List<Object?> parameters = const []}) =>
      DatabaseStatements.internalSql(sql: sql, parameters: parameters);

  /// Closes the pool, the replica and the direct pool, letting queries in
  /// flight finish.
  ///
  /// `Services.dispose()` calls it at shutdown. Once it returns, every
  /// member throws a [NotInitializedError] until [initialize] runs again; it
  /// does nothing before [initialize].
  static Future<void> dispose() async {
    await Reactions.dispose();
    final pools = InitializedPools.current;
    InitializedPools.current = null;
    _isInitialized.set(false);
    await pools?.dispose();
  }

  /// Whether the database is connected, now and as it changes: `false`
  /// before [initialize] completes and after [dispose].
  static Observable<bool> get isInitialized => _isInitialized.observable();
}
