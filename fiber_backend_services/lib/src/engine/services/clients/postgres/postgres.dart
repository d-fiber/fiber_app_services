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
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';
import 'package:fiber_backend_services/src/engine/services/call/mailbox.dart';
import 'package:meta/meta.dart';

part 'reactions.dart';

/// The operations of `engine_services` this file calls.
abstract final class _Op {
  /// `POSTGRES_POOL`.
  static const int pool = 0x10F0;

  /// `POSTGRES_EXECUTE`.
  static const int execute = 0x10F1;

  /// `POSTGRES_LEASE`.
  static const int lease = 0x10F2;

  /// `POSTGRES_LEASE_EXECUTE`.
  static const int leaseExecute = 0x10F3;

  /// `POSTGRES_RELEASE`.
  static const int release = 0x10F4;

  /// `POSTGRES_DISPOSE`.
  static const int dispose = 0x10F5;

  /// `POSTGRES_LEASE_EXECUTE_BETWEEN`.
  static const int leaseExecuteBetween = 0x10F6;

  /// `POSTGRES_TRUSTS`.
  static const int trusts = 0x10F7;

  /// `POSTGRES_MIGRATE`.
  static const int migrate = 0x10F8;

  /// `POSTGRES_TX_BEGIN`.
  static const int txBegin = 0x2030;

  /// `POSTGRES_TX_EXECUTE`.
  static const int txExecute = 0x2031;

  /// `POSTGRES_TX_SAVEPOINT`.
  static const int txSavepoint = 0x2032;

  /// `POSTGRES_TX_RELEASE`.
  static const int txRelease = 0x2033;

  /// `POSTGRES_TX_END`.
  static const int txEnd = 0x2034;

  /// `POSTGRES_TX_ONCE`.
  static const int txOnce = 0x2035;
}

/// The codes a call of a transaction may fail with past those of a
/// statement.
abstract final class _Refused {
  /// A statement of a frame whose body ended.
  static const int ended = 5;

  /// A statement of a frame while one nested in it runs.
  static const int nested = 6;

  /// The error of the host that aborted the transaction.
  static const int host = 7;

  /// A statement that does not run in one round trip.
  static const int notOnce = 8;
}

/// Whether [pem] is a certificate authority a [PostgresPoolHandle] can
/// trust, read as the pool reads it, so that a bad `DATABASE_CA_CERT` is
/// refused when the address is read rather than at the first connection.
///
/// ```dart
/// isPostgresAuthority('not a certificate'); // false
/// ```
bool isPostgresAuthority(String pem) => kitCall(op: _Op.trusts, write: (arguments) => arguments.text(pem)).boolean();

/// The types a statement may give its parameters, by their number in
/// Postgres.
abstract final class PostgresTypes {
  /// The type Postgres infers from where the parameter stands.
  static const int unspecified = 0;

  /// `boolean`.
  static const int boolean = 16;

  /// `integer`.
  static const int integer = 23;

  /// `text`.
  static const int text = 25;
}

/// One host of a Postgres address: a host name and port, or the directory
/// of a Unix socket when [isSocket].
///
/// ```dart
/// const PostgresEndpoint(host: 'db', port: 5432);
/// const PostgresEndpoint(host: '/var/run/postgresql', port: 5432, isSocket: true);
/// ```
final class PostgresEndpoint {
  /// The host name or address, or the directory of the socket.
  final String host;

  /// The port, which also names the socket file.
  final int port;

  /// Whether [host] is the directory of a Unix socket.
  final bool isSocket;

  /// The host [host] on [port], a socket directory when [isSocket].
  const PostgresEndpoint({required this.host, required this.port, this.isSocket = false});
}

/// How the connections of a pool are protected.
enum PostgresEncryption {
  /// In the clear, `sslmode=disable`.
  disable,

  /// In TLS, any certificate accepted, `sslmode=require`.
  require,

  /// In TLS, the certificate checked against the name of the host,
  /// `sslmode=verify-full`.
  verifyFull,
}

/// The kind of session a connection needs, `target_session_attrs`, in the
/// order Rust numbers them.
enum PostgresTarget {
  /// Any session.
  any,

  /// A session whose transactions accept writes.
  readWrite,

  /// A session whose transactions refuse writes.
  readOnly,

  /// A server not in recovery.
  primary,

  /// A server in recovery.
  standby,

  /// A server in recovery, or any when none is.
  preferStandby,
}

/// A refusal of Postgres, with every field of its error.
final class PostgresServerError implements Exception {
  /// `ERROR`, `FATAL` or `PANIC`, in the language of the server.
  final String severity;

  /// The SQLSTATE, five characters such as `23505`.
  final String code;

  /// The primary message.
  final String message;

  /// What the server adds to [message], or null.
  final String? detail;

  /// What the server suggests, or null.
  final String? hint;

  /// The schema the error concerns, or null.
  final String? schemaName;

  /// The table the error concerns, or null.
  final String? tableName;

  /// The column the error concerns, or null.
  final String? columnName;

  /// The data type the error concerns, or null.
  final String? dataTypeName;

  /// The constraint the error concerns, or null.
  final String? constraintName;

  /// The routine of the server that raised it, or null.
  final String? routine;

  /// The place in the text of the statement, from 1, or null.
  final int? position;

  /// The error Postgres sent.
  const PostgresServerError({
    required this.severity,
    required this.code,
    required this.message,
    this.detail,
    this.hint,
    this.schemaName,
    this.tableName,
    this.columnName,
    this.dataTypeName,
    this.constraintName,
    this.routine,
    this.position,
  });

  @override
  String toString() => 'PostgresServerError $code: $message';
}

/// A failure to reach Postgres, or a connection that broke.
final class PostgresUnavailable implements Exception {
  /// What went wrong.
  final String message;

  /// A failure explained by [message].
  const PostgresUnavailable(this.message);

  @override
  String toString() => 'PostgresUnavailable: $message';
}

/// A value of a type the binding does not read, as Postgres sent it.
final class PostgresUndecoded {
  /// The type of the value.
  final int typeOid;

  /// Its bytes, in the binary form of the type.
  final Uint8List bytes;

  /// The value of type [typeOid] in its binary form [bytes].
  const PostgresUndecoded({required this.typeOid, required this.bytes});
}

/// A row a statement answered: a value per column, in their order.
final class PostgresRow extends UnmodifiableListView<Object?> {
  /// The name of each column of the statement.
  final List<String> _columns;

  /// The row of [source], a value per column of [_columns].
  PostgresRow(super.source, this._columns);

  /// This row by the name of its columns.
  Map<String, Object?> toColumnMap() => {
    for (var index = 0; index < _columns.length; index++) _columns[index]: this[index],
  };
}

/// What a statement answered: the rows it returned, in their order, and
/// how many it changed.
final class PostgresAnswer extends UnmodifiableListView<PostgresRow> {
  /// How many rows the statement changed or returned, as Postgres counts
  /// them, 0 for one that says none.
  final int affectedRows;

  /// The name of each column, empty when no row came back.
  final List<String> columns;

  /// An answer of [affectedRows] holding [rows], whose values follow
  /// [columns].
  PostgresAnswer({required this.affectedRows, required this.columns, required List<PostgresRow> rows}) : super(rows);
}

/// A pool of connections to Postgres, run in Rust by `fiber_scribe_core/services`:
/// the first host of its address that answers with the kind of session it
/// asks for, its connections kept and checked, written once for every
/// language.
///
/// A parameter is sent as text, of the type the statement gives it or of
/// the type Postgres infers from where it stands: `null`, a [bool], an
/// [int], a [double], a [String], a [Uint8List], a [DateTime], a [Map]
/// written as JSON, or a [List] of them written as an array. A column comes
/// back as `null`, a [bool], an [int], a [double], a [String] (also for a
/// `numeric` and a `uuid`), a [Uint8List], a [DateTime] in UTC for a
/// timestamp or a date, the decoded JSON of a `json` or `jsonb`, a [List]
/// for an array, or a [PostgresUndecoded].
///
/// A failure throws a [PostgresServerError] when Postgres refused the
/// statement, `57014` for one past its timeout, which is cancelled on the
/// server and keeps its connection; a [PostgresUnavailable] when Postgres
/// could not be reached or the connection broke, naming the host; a
/// [TimeoutException] when a connection did not open in time, or a
/// cancelled statement did not answer; and a [StateError] once the pool is
/// disposed of.
///
/// ```dart
/// final pool = await PostgresPoolHandle.initialize(endpoints: [const PostgresEndpoint(host: 'db', port: 5432)], database: 'app', user: 'app');
/// final answer = await pool.execute(r'SELECT $1::int + 1 AS next', parameters: [41]);
/// answer.single.toColumnMap(); // {next: 42}
/// ```
final class PostgresPoolHandle {
  /// The number of the pool in Rust.
  final int _handle;

  /// Whether [dispose] ran.
  bool _isDisposed = false;

  PostgresPoolHandle._({
    required List<PostgresEndpoint> endpoints,
    required String database,
    required String user,
    String? password,
    PostgresEncryption encryption = PostgresEncryption.verifyFull,
    String? certificateAuthority,
    int maxConnections = 1,
    Duration connectTimeout = const Duration(seconds: 15),
    Duration queryTimeout = const Duration(seconds: 30),
    String application = 'backend',
    PostgresTarget target = PostgresTarget.any,
    String? onOpen,
  }) : _handle = kitCall(
         op: _Op.pool,
         write: (arguments) {
           arguments.u32(endpoints.length);
           for (final endpoint in endpoints) {
             arguments
               ..text(endpoint.host)
               ..u32(endpoint.port)
               ..u8(endpoint.isSocket ? 1 : 0);
           }
           arguments
             ..text(database)
             ..text(user)
             ..optionalText(password)
             ..u8(encryption.index)
             ..optionalText(certificateAuthority)
             ..u32(maxConnections)
             ..i64(connectTimeout.inMilliseconds)
             ..i64(queryTimeout.inMilliseconds)
             ..text(application)
             ..u8(target.index)
             ..optionalText(onOpen);
         },
       ).u64() {
    kitHandles.attach(this, _handle);
  }

  /// A pool on [endpoints], tried in their order, of at most
  /// [maxConnections] connections to [database] as [user], whose sessions
  /// are of the kind [target], ready; no connection is opened yet.
  ///
  /// [certificateAuthority] is a PEM certificate trusted alone with
  /// [PostgresEncryption.verifyFull]. [onOpen] holds the statements each new
  /// connection runs once its session is checked, in one exchange.
  static Future<PostgresPoolHandle> initialize({
    required List<PostgresEndpoint> endpoints,
    required String database,
    required String user,
    String? password,
    PostgresEncryption encryption = PostgresEncryption.verifyFull,
    String? certificateAuthority,
    int maxConnections = 1,
    Duration connectTimeout = const Duration(seconds: 15),
    Duration queryTimeout = const Duration(seconds: 30),
    String application = 'backend',
    PostgresTarget target = PostgresTarget.any,
    String? onOpen,
  }) async => PostgresPoolHandle._(
    endpoints: endpoints,
    database: database,
    user: user,
    password: password,
    encryption: encryption,
    certificateAuthority: certificateAuthority,
    maxConnections: maxConnections,
    connectTimeout: connectTimeout,
    queryTimeout: queryTimeout,
    application: application,
    target: target,
    onOpen: onOpen,
  );

  /// Whether [dispose] ran, after which every lease is refused.
  bool get isDisposed => _isDisposed;

  /// The number of the pool in Rust, which the readiness probe of the
  /// engine names it by.
  @internal
  int get handle => _handle;

  /// What [sql] answers with [parameters], on a connection of this pool.
  ///
  /// [types] gives the type of each parameter by its number, 0 or past
  /// the list for the type Postgres infers. With [isSimple], [sql] runs in
  /// the simple protocol, statements without parameters separated by
  /// semicolons, and answers no row. [timeout] bounds the statement, the
  /// timeout of the pool when null, none when [Duration.zero].
  ///
  /// With [isDescribed], the statement is described before it runs, one
  /// exchange more, so that the driver learns the type of each column
  /// before the first row arrives. SQL whose columns the caller did not
  /// write asks for it: a column of a type the driver does not know yet, an
  /// enum or a composite created after the connection opened, would
  /// otherwise hang the connection past a handful of rows, until the
  /// timeout closes it. The label of an enum comes back as a [String].
  ///
  /// ```dart
  /// await pool.execute('SELECT mood FROM people', describe: true);
  /// ```
  Future<PostgresAnswer> execute(
    String sql, {
    List<Object?> parameters = const [],
    List<int> types = const [],
    bool isSimple = false,
    bool isDescribed = false,
    Duration? timeout,
  }) => _statement(
    op: _Op.execute,
    handle: _handle,
    sql: sql,
    parameters: parameters,
    types: types,
    isSimple: isSimple,
    isDescribed: isDescribed,
    timeout: timeout,
  );

  /// A connection of this pool, lent until [PostgresLease.release], for a
  /// transaction whose statements run one after the other on it.
  Future<PostgresLease> lease() async {
    final answer = await ServiceMailbox.call(
      _Op.lease,
      (arguments) => arguments.u64(_handle),
    );
    if (answer.u8() case final code when code != 0) _fail(code: code, answer: answer);
    return PostgresLease._(answer.u64());
  }

  /// What [sql] answers with [parameters], run with [settings] in a
  /// transaction of its own on a connection of this pool, in one round
  /// trip; null, without sending anything, when [settings] are empty or
  /// one of them holds a character that could end a string literal.
  ///
  /// A statement on a table under row-level security needs its settings
  /// in a transaction: `BEGIN` and the settings leave just before [sql]
  /// and `COMMIT` just after it, without waiting. A statement that fails
  /// ends its transaction as `COMMIT` turns into `ROLLBACK`, so the
  /// connection goes back to the pool out of any transaction; one whose
  /// state is not known is closed. A value enters the text only when it
  /// holds nothing but letters, digits and `_.:@/+=,"-`; for any other,
  /// the caller opens a [PostgresTransaction], which sets it with
  /// parameters.
  ///
  /// ```dart
  /// await pool.once(sql: 'SELECT * FROM orders', settings: [const PostgresSetting(name: 'fiber.owner', value: 'a1')]);
  /// ```
  Future<PostgresAnswer?> once({
    required String sql,
    required List<PostgresSetting> settings,
    List<Object?> parameters = const [],
    List<int> types = const [],
    bool isSimple = false,
    bool isDescribed = false,
    Duration? timeout,
  }) async {
    final answer = await ServiceMailbox.call(_Op.txOnce, (arguments) {
      arguments.u64(_handle);
      _writeSettings(arguments: arguments, settings: settings);
      _writeStatement(
        arguments: arguments,
        sql: sql,
        parameters: parameters,
        types: types,
        isSimple: isSimple,
        isDescribed: isDescribed,
        timeout: timeout,
      );
    });
    final code = answer.u8();
    if (code == _Refused.notOnce) return null;
    if (code != 0) _fail(code: code, answer: answer);
    return _readRows(answer);
  }

  /// Closes the idle connections and refuses every lease after; a
  /// connection in use closes when it comes back. Does nothing the second
  /// time.
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    kitCall(op: _Op.dispose, write: (arguments) => arguments.u64(_handle));
  }

  /// Migrates the database of this pool once, whichever instance takes the
  /// lock first: the tables scribe keeps for each of [own], then each
  /// migration of [migrations] not applied yet, by owner in order, the
  /// first being version 1.
  ///
  /// [onEvent] hears each migration as it starts and each index a failed
  /// concurrent build left invalid as it is dropped. Throws a
  /// [PostgresMigrationChanged] or a [PostgresMigrationMissing] when the
  /// list no longer matches what was applied, a [StateError] when another
  /// instance held the lock for more than 30 minutes, and the failure of a
  /// statement as [execute] does.
  ///
  /// ```dart
  /// await pool.migrate(own: ['database'], migrations: {'app': [const PostgresMigration(name: 'create', sql: 'CREATE TABLE t (id int)')]});
  /// ```
  Future<void> migrate({
    List<String> own = const [],
    Map<String, List<PostgresMigration>> migrations = const {},
    void Function(PostgresMigrationEvent event)? onEvent,
  }) async {
    final stream = ServiceMailbox.stream(
      _Op.migrate,
      (arguments) {
        arguments
          ..u64(_handle)
          ..texts(own)
          ..u32(migrations.length);
        for (final MapEntry(key: owner, value: list) in migrations.entries) {
          arguments
            ..text(owner)
            ..u32(list.length);
          for (final migration in list) {
            arguments
              ..text(migration.name)
              ..text(migration.sql)
              ..u8(migration.isTransactional ? 1 : 0);
          }
        }
      },
      (event) => onEvent?.call(switch (event.u8()) {
        1 => PostgresMigrationApplying(
          owner: event.text(),
          version: event.u32(),
          name: event.text(),
        ),
        _ => PostgresIndexDropped(event.text()),
      }),
    );
    final answer = await stream.done;
    switch (answer.u8()) {
      case 0:
        answer.end();
      case 5:
        throw PostgresMigrationChanged(
          owner: answer.text(),
          version: answer.u32(),
          applied: answer.text(),
          current: answer.text(),
        );
      case 6:
        throw PostgresMigrationMissing(
          owner: answer.text(),
          version: answer.u32(),
          name: answer.text(),
        );
      case 7:
        throw StateError(
          'Another instance held the lock of the migrations for more than '
          '30 minutes.',
        );
      case 8:
        throw ArgumentError.value(answer.text(), 'own', 'owns no tables');
      case final code:
        _fail(code: code, answer: answer);
    }
  }
}

/// A migration as [PostgresPoolHandle.migrate] runs it.
final class PostgresMigration {
  /// The name it is recorded under.
  final String name;

  /// Its SQL, run in the simple protocol.
  final String sql;

  /// Whether it runs in a transaction.
  final bool isTransactional;

  /// The migration [name], running [sql] in a transaction unless
  /// [isTransactional] is false, as `CREATE INDEX CONCURRENTLY` needs.
  const PostgresMigration({
    required this.name,
    required this.sql,
    this.isTransactional = true,
  });
}

/// What [PostgresPoolHandle.migrate] does, told as it does it.
sealed class PostgresMigrationEvent {
  const PostgresMigrationEvent();
}

/// The migration [version] of [owner], named [name], starts.
final class PostgresMigrationApplying extends PostgresMigrationEvent {
  /// Its owner.
  final String owner;

  /// Its version, from 1.
  final int version;

  /// Its name.
  final String name;

  /// The migration [version] of [owner], named [name].
  const PostgresMigrationApplying({
    required this.owner,
    required this.version,
    required this.name,
  });
}

/// The [index] a failed concurrent build left invalid is dropped.
final class PostgresIndexDropped extends PostgresMigrationEvent {
  /// The index, qualified by its schema.
  final String index;

  /// The drop of [index].
  const PostgresIndexDropped(this.index);
}

/// The migration [version] of [owner] was applied as [applied], and is
/// now [current], or its SQL changed when both names agree.
final class PostgresMigrationChanged implements Exception {
  /// Its owner.
  final String owner;

  /// Its version.
  final int version;

  /// The name it was applied under.
  final String applied;

  /// The name it has now.
  final String current;

  /// The change of the migration [version] of [owner].
  const PostgresMigrationChanged({
    required this.owner,
    required this.version,
    required this.applied,
    required this.current,
  });

  @override
  String toString() => 'PostgresMigrationChanged: $owner $version, "$applied" now "$current"';
}

/// The migration [version] of [owner] was applied as [name], and the list
/// stops before it.
final class PostgresMigrationMissing implements Exception {
  /// Its owner.
  final String owner;

  /// Its version.
  final int version;

  /// The name it was applied under.
  final String name;

  /// The loss of the migration [version] of [owner].
  const PostgresMigrationMissing({
    required this.owner,
    required this.version,
    required this.name,
  });

  @override
  String toString() => 'PostgresMigrationMissing: $owner $version, "$name"';
}

/// A connection lent by a [PostgresPoolHandle] until it is released.
final class PostgresLease {
  /// The number of the loan in Rust.
  final int _handle;

  /// The loan numbered [_handle] in Rust.
  PostgresLease._(this._handle) {
    kitHandles.attach(this, _handle);
  }

  /// What [sql] answers on this connection, as
  /// [PostgresPoolHandle.execute] says.
  ///
  /// [before] and [after] are statements without values, such as the
  /// `BEGIN` and the settings of a transaction, and its `COMMIT`, sent in
  /// the simple protocol just before and just after [sql] without waiting
  /// for any answer, so that the three cost one round trip where they
  /// would cost three. Postgres runs them in that order. An error in
  /// [before] aborts the transaction it opens or continues, so [sql] then
  /// fails rather than run without them, and the error thrown is the one of
  /// [before]; a `COMMIT` in [after] ends a transaction whose [sql] failed
  /// as a `ROLLBACK`, and its own error is thrown when [sql] succeeded.
  ///
  /// ```dart
  /// await lease.execute(
  ///   r'SELECT * FROM orders WHERE id = $1',
  ///   parameters: [id],
  ///   before: "BEGIN; SELECT set_config('fiber.owner', 'a1', true)",
  ///   after: 'COMMIT',
  /// );
  /// ```
  ///
  /// A failure Postgres did not answer, a timeout or a lost socket, leaves
  /// the connection in a state that is not known, and it is closed when it
  /// is released.
  Future<PostgresAnswer> execute({
    required String sql,
    List<Object?> parameters = const [],
    List<int> types = const [],
    bool isSimple = false,
    bool isDescribed = false,
    String? before,
    String? after,
    Duration? timeout,
  }) => _statement(
    op: before == null && after == null ? _Op.leaseExecute : _Op.leaseExecuteBetween,
    handle: _handle,
    sql: sql,
    parameters: parameters,
    types: types,
    isSimple: isSimple,
    isDescribed: isDescribed,
    timeout: timeout,
    isBetween: before != null || after != null,
    before: before,
    after: after,
  );

  /// Gives this connection back to its pool, or closes it when [isDiscarded];
  /// a second call does nothing.
  Future<void> release({bool isDiscarded = false}) async => (await ServiceMailbox.call(
    _Op.release,
    (arguments) => arguments
      ..u64(_handle)
      ..u8(isDiscarded ? 1 : 0),
  )).u8();
}

/// A setting of a transaction, set for it only, `set_config(name, value,
/// true)`, so that it never outlives it on a connection the pool lends to
/// the next caller.
///
/// Two settings of the same name and value are equal, so that a test
/// compares the settings a scope gives.
@immutable
final class PostgresSetting {
  /// Its name, such as `fiber.owner`.
  final String name;

  /// Its value.
  final String value;

  /// The setting [name], of [value].
  const PostgresSetting({required this.name, required this.value});

  @override
  bool operator ==(Object other) => other is PostgresSetting && other.name == name && other.value == value;

  @override
  int get hashCode => Object.hash(name, value);

  @override
  String toString() => '$name=$value';
}

/// A transaction run by the engine on a connection a pool lent it, which
/// the host reaches by its handle and the frame of each body: the
/// outermost, [root], and each nested under a savepoint.
///
/// The engine sends `BEGIN`, the settings, the savepoints and their
/// releases with the statement after them, in one round trip, and runs the
/// calls in the order they were made, each once the one before ended: two
/// statements started at once never run beside each other, and a statement
/// never reads the settings of the one sent after it. A transaction whose
/// body sent nothing sends nothing.
///
/// A statement may set the settings it reads, sent only when they change,
/// and run guarded, under a savepoint rolled back to when Postgres refuses
/// it with an error that refuses a write, so that the transaction stays
/// usable. Any other failure aborts the transaction: Postgres refuses
/// every statement after, and the end rolls it back and throws it.
///
/// ```dart
/// final transaction = await PostgresTransaction.begin(pool: pool);
/// await transaction.execute(PostgresTransaction.root, 'INSERT INTO notes VALUES (1)');
/// await transaction.end(isCommitted: true);
/// ```
final class PostgresTransaction {
  /// The frame of the outermost body.
  static const int root = 0;

  /// The number of the transaction in Rust.
  final int _handle;

  /// Whether the transaction runs `SERIALIZABLE`.
  final bool isSerializable;

  /// The first error of the host that aborted the transaction, a statement
  /// it could not write, thrown again by the end.
  Object? _hostFailure;

  /// The stack trace of [_hostFailure], set with it.
  late StackTrace _hostTrace;

  /// The transaction numbered [_handle] in Rust.
  PostgresTransaction._({required this._handle, required this.isSerializable}) {
    kitHandles.attach(this, _handle);
  }

  /// A transaction on a connection of [pool], with [settings] set for it,
  /// `SERIALIZABLE` when [isSerializable]; nothing is sent before its first
  /// statement.
  ///
  /// Throws as [PostgresPoolHandle.lease] does.
  static Future<PostgresTransaction> begin({
    required PostgresPoolHandle pool,
    List<PostgresSetting> settings = const [],
    bool isSerializable = false,
  }) async {
    final answer = await ServiceMailbox.call(_Op.txBegin, (arguments) {
      arguments.u64(pool._handle);
      _writeSettings(arguments: arguments, settings: settings);
      arguments.u8(isSerializable ? 1 : 0);
    });
    if (answer.u8() case final code when code != 0) _fail(code: code, answer: answer);
    return PostgresTransaction._(handle: answer.u64(), isSerializable: isSerializable);
  }

  /// What [sql] answers in [frame], as [PostgresPoolHandle.execute] says,
  /// once every call made before it ended.
  ///
  /// [settings] are those the statement reads, null to leave those in
  /// force. With [isGuarded], the statement runs under a savepoint rolled
  /// back to when Postgres refuses it with an error that refuses a write.
  /// [isTrusted] says whether it leaves the settings as they were: after
  /// raw SQL, which may set them itself, the next statement sets its own
  /// again.
  ///
  /// Throws a [StateError] when the body of [frame] ended, or while a frame
  /// nested in it runs. A parameter of a kind no statement takes aborts the
  /// transaction, and its [ArgumentError] is thrown.
  Future<PostgresAnswer> execute(
    int frame,
    String sql, {
    List<Object?> parameters = const [],
    List<int> types = const [],
    bool isSimple = false,
    bool isDescribed = false,
    Duration? timeout,
    List<PostgresSetting>? settings,
    bool isGuarded = false,
    bool isTrusted = true,
  }) async {
    void head(KitWriter arguments) {
      arguments
        ..u64(_handle)
        ..u64(frame)
        ..u8(settings == null ? 0 : 1);
      if (settings != null) _writeSettings(arguments: arguments, settings: settings);
      arguments
        ..u8(isGuarded ? 1 : 0)
        ..u8(isTrusted ? 1 : 0);
    }

    Object? failure;
    StackTrace? trace;
    Future<KitReader> call;
    try {
      call = ServiceMailbox.call(_Op.txExecute, (arguments) {
        head(arguments);
        arguments.u8(1);
        _writeStatement(
          arguments: arguments,
          sql: sql,
          parameters: parameters,
          types: types,
          isSimple: isSimple,
          isDescribed: isDescribed,
          timeout: timeout,
        );
      });
    } on Object catch (error, stackTrace) {
      failure = error;
      trace = stackTrace;
      if (_hostFailure == null) {
        _hostFailure = error;
        _hostTrace = stackTrace;
      }
      call = ServiceMailbox.call(_Op.txExecute, (arguments) {
        head(arguments);
        arguments.u8(0);
      });
    }
    final answer = await call;
    final code = answer.u8();
    if (code == _Refused.host && failure != null) Error.throwWithStackTrace(failure, trace!);
    if (code != 0) _refuse(code: code, answer: answer);
    return _readRows(answer);
  }

  /// Opens a frame nested in [frame], under a savepoint that leaves with
  /// its first statement, and answers its number.
  ///
  /// Throws a [StateError] as [execute] does.
  Future<int> savepoint(int frame) async {
    final answer = await ServiceMailbox.call(
      _Op.txSavepoint,
      (arguments) => arguments
        ..u64(_handle)
        ..u64(frame),
    );
    if (answer.u8() case final code when code != 0) _refuse(code: code, answer: answer);
    return answer.u64();
  }

  /// Ends the nested [frame], whose body [isFailed] when it threw: rolled
  /// back to its savepoint then, or when a statement of it aborted the
  /// transaction.
  ///
  /// Answers the error that aborted the transaction, which a body that
  /// returned throws, or null. The statements of [frame] still waiting
  /// are refused from now on.
  Future<Object?> release({required int frame, required bool isFailed}) async {
    final answer = await ServiceMailbox.call(
      _Op.txRelease,
      (arguments) => arguments
        ..u64(_handle)
        ..u64(frame)
        ..u8(isFailed ? 1 : 0),
    );
    final code = answer.u8();
    if (code == 0) return null;
    try {
      _refuse(code: code, answer: answer);
    } on Object catch (error) {
      return error;
    }
  }

  /// Ends the transaction once every call made before ended: `COMMIT`
  /// when [isCommitted] and nothing aborted it, `ROLLBACK` otherwise; then
  /// gives the connection back, closed when its state is not known.
  ///
  /// Throws the error that aborted the transaction when [isCommitted]
  /// although one did, or the failure of its `COMMIT`. The statements of
  /// the outermost frame still waiting are refused from now on.
  Future<void> end(bool isCommitted) async {
    final answer = await ServiceMailbox.call(
      _Op.txEnd,
      (arguments) => arguments
        ..u64(_handle)
        ..u8(isCommitted ? 1 : 0),
    );
    if (answer.u8() case final code when code != 0) _refuse(code: code, answer: answer);
  }

  /// Throws the failure of code [code] that [answer] holds.
  Never _refuse({required int code, required KitReader answer}) {
    switch (code) {
      case _Refused.ended:
        throw StateError(
          'A query ran after the transaction it was started in had ended. '
          'Await it inside Postgres.transaction, or start it outside.',
        );
      case _Refused.nested:
        throw StateError(
          'A query ran while a transaction nested in its own did: await the '
          'nested Postgres.transaction before anything else of the outer one.',
        );
      case _Refused.host:
        Error.throwWithStackTrace(_hostFailure!, _hostTrace);
      default:
        _fail(code: code, answer: answer);
    }
  }
}

/// The answer of [op] on [handle] for [sql].
Future<PostgresAnswer> _statement({
  required int op,
  required int handle,
  required String sql,
  required List<Object?> parameters,
  required List<int> types,
  required bool isSimple,
  required bool isDescribed,
  required Duration? timeout,
  bool isBetween = false,
  String? before,
  String? after,
}) async {
  final answer = await ServiceMailbox.call(op, (arguments) {
    arguments.u64(handle);
    if (isBetween) {
      arguments
        ..optionalText(before)
        ..optionalText(after);
    }
    _writeStatement(
      arguments: arguments,
      sql: sql,
      parameters: parameters,
      types: types,
      isSimple: isSimple,
      isDescribed: isDescribed,
      timeout: timeout,
    );
  });
  if (answer.u8() case final code when code != 0) _fail(code: code, answer: answer);
  return _readRows(answer);
}

/// Writes the statement [sql] as Rust reads it: its text, its protocol,
/// its timeout, the types of its parameters and the parameters.
void _writeStatement({
  required KitWriter arguments,
  required String sql,
  required List<Object?> parameters,
  required List<int> types,
  required bool isSimple,
  required bool isDescribed,
  required Duration? timeout,
}) {
  arguments
    ..text(sql)
    ..u8(
      isSimple
          ? 1
          : isDescribed
          ? 2
          : 0,
    )
    ..i64(timeout?.inMilliseconds ?? -1)
    ..u32(types.length);
  types.forEach(arguments.u32);
  _writeParameters(arguments: arguments, parameters: parameters);
}

/// Writes [settings]: their count, then each name and value.
void _writeSettings({required KitWriter arguments, required List<PostgresSetting> settings}) {
  arguments.u32(settings.length);
  for (final setting in settings) {
    arguments
      ..text(setting.name)
      ..text(setting.value);
  }
}

/// The rows that follow the code 0 of [answer].
PostgresAnswer _readRows(KitReader answer) {
  final affected = answer.u64();
  final columns = <String>[];
  for (var count = answer.u32(); count > 0; count--) {
    columns.add(answer.text());
    answer.u32();
  }
  final rows = [
    for (var count = answer.u32(); count > 0; count--)
      PostgresRow([
        for (var column = 0; column < columns.length; column++) _value(answer),
      ], columns),
  ];
  answer.end();
  return PostgresAnswer(affectedRows: affected, columns: columns, rows: rows);
}

/// Throws the failure of code [code] that [answer] holds.
Never _fail({required int code, required KitReader answer}) {
  switch (code) {
    case 1:
      throw PostgresServerError(
        severity: answer.text(),
        code: answer.text(),
        message: answer.text(),
        detail: answer.optionalText(),
        hint: answer.optionalText(),
        schemaName: answer.optionalText(),
        tableName: answer.optionalText(),
        columnName: answer.optionalText(),
        dataTypeName: answer.optionalText(),
        constraintName: answer.optionalText(),
        routine: answer.optionalText(),
        position: switch (answer.u32()) {
          0 => null,
          final at => at,
        },
      );
    case 2:
      throw PostgresUnavailable(answer.text());
    case 3:
      throw StateError('The pool of Postgres is closed.');
    default:
      throw TimeoutException(answer.text());
  }
}

/// Writes [parameters] as Rust reads them: their count, then each tagged.
void _writeParameters({required KitWriter arguments, required List<Object?> parameters}) {
  arguments.u32(parameters.length);
  for (final parameter in parameters) {
    _writeParameter(arguments: arguments, parameter: parameter);
  }
}

/// Writes [parameter], its tag then its value.
///
/// Throws an [ArgumentError] for a value of a kind a parameter cannot be.
void _writeParameter({required KitWriter arguments, required Object? parameter}) {
  switch (parameter) {
    case null:
      arguments.u8(0);
    case final bool isValue:
      arguments
        ..u8(1)
        ..u8(isValue ? 1 : 0);
    case final int value:
      arguments
        ..u8(2)
        ..i64(value);
    case final double value:
      arguments
        ..u8(3)
        ..f64(value);
    case final String value:
      arguments
        ..u8(4)
        ..text(value);
    case final Uint8List value:
      arguments
        ..u8(5)
        ..bytes(value);
    case final Map<Object?, Object?> value:
      arguments
        ..u8(6)
        ..text(jsonEncode(value));
    case final DateTime value:
      arguments
        ..u8(7)
        ..i64(value.microsecondsSinceEpoch)
        ..u8(value.isUtc ? 1 : 0);
      if (!value.isUtc) arguments.i64(value.timeZoneOffset.inMinutes);
    case final List<Object?> value:
      arguments.u8(8);
      _writeParameters(arguments: arguments, parameters: value);
    default:
      throw ArgumentError.value(
        parameter,
        'parameter',
        'is not a value a statement of Postgres takes',
      );
  }
}

/// The next value of [answer], as Rust writes it.
Object? _value(KitReader answer) => switch (answer.u8()) {
  0 => null,
  1 => answer.boolean(),
  2 => answer.i64(),
  3 => answer.f64(),
  4 => answer.text(),
  5 => answer.bytes(),
  6 => jsonDecode(answer.text()),
  7 || 8 => DateTime.fromMicrosecondsSinceEpoch(answer.i64(), isUtc: true),
  9 => [for (var count = answer.u32(); count > 0; count--) _value(answer)],
  _ => PostgresUndecoded(typeOid: answer.u32(), bytes: answer.bytes()),
};
