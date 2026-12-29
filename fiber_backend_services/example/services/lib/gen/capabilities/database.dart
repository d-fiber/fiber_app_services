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

// GENERATED CODE - DO NOT MODIFY BY HAND

// ignore_for_file: type=lint

import 'package:fiber_backend_services/fiber_backend_services.dart';
import 'package:fiber_backend_services/generated.dart';

/// The identifier of a row of [Todo].
extension type const TodoId(String value) implements String {}

/// A row of `todos`, declared by `todos` in `*.alchemy`.
final class Todo implements JsonModel {
  /// The row of the given columns.
  const Todo({required this.id, required this.title, required this.done, required this.createdAt});

  /// The row [json] holds, as Postgres writes it.
  factory Todo.fromJson(Map<String, Object?> json) => _$TodoFromJson(json);

  /// The column `id` of `todos`.
  final TodoId id;

  /// The column `title` of `todos`.
  final String title;

  /// The column `done` of `todos`.
  final bool done;

  /// The column `created_at` of `todos`.
  final DateTime createdAt;

  @override
  Map<String, Object?> toJson() => _$TodoToJson(this);
}

Todo _$TodoFromJson(Map<String, Object?> json) => Todo(
  id: json['id']! as TodoId,
  title: json['title']! as String,
  done: json['done']! as bool,
  createdAt: pgDecodeTimestamptz(json['created_at']),
);

Map<String, Object?> _$TodoToJson(Todo value) => {
  'id': value.id,
  'title': value.title,
  'done': value.done,
  'created_at': pgEncodeTimestamptz(value.createdAt),
};

/// The values an insert or a save of [Todo] writes.
///
/// The columns the database fills are not here, and a column with a
/// default or the owner may be left null: the default applies, and the
/// owner is the caller.
final class TodoDraft {
  /// A row of [Todo] to write.
  const TodoDraft({required this.title, this.id, this.done, this.createdAt});

  /// The draft that writes [row] again, every column but those the
  /// database fills.
  factory TodoDraft.of(Todo row) => TodoDraft(id: row.id, title: row.title, done: row.done, createdAt: row.createdAt);

  /// A draft for a test: each value given, and for each other column that
  /// requires one, a sample its type and its rule accept.
  factory TodoDraft.sample({TodoId? id, String? title, bool? done, DateTime? createdAt}) =>
      TodoDraft(id: id, title: title ?? 'sample', done: done, createdAt: createdAt);

  /// The column `id`.
  final TodoId? id;

  /// The column `title`.
  final String title;

  /// The column `done`.
  final bool? done;

  /// The column `created_at`.
  final DateTime? createdAt;
}

Map<String, Object?> _$TodoDraftToRow(TodoDraft value) => {
  'id': ?value.id,
  'title': pgCheckNotBlank(value: value.title, field: 'title'),
  'done': ?value.done,
  if (value.createdAt != null) 'created_at': pgEncodeTimestamptz(value.createdAt!),
};

/// The typed columns of [Todo], on which a `where` writes its conditions.
final class TodoWhere extends Where<TodoWhere> {
  @override
  TodoWhere fresh() => TodoWhere();

  /// The column `id`.
  Field<TodoWhere, TodoId> get id => equality<TodoId>(name: 'id', decode: (json) => json! as TodoId);

  /// The column `title`.
  TextField<TodoWhere, String> get title => text<String>(name: 'title', decode: (json) => json! as String);

  /// The column `done`.
  Field<TodoWhere, bool> get done => equality<bool>(name: 'done', decode: (json) => json! as bool);

  /// The column `created_at`.
  OrderedField<TodoWhere, DateTime> get createdAt =>
      ordered<DateTime>(name: 'created_at', decode: pgDecodeTimestamptz, encode: pgEncodeTimestamptz);
}

/// The values an update of [Todo] sets, one setter per column that may
/// be written: the key, the owner and the columns the database fills have
/// none.
final class TodoUpdate extends Updates<TodoUpdate> {
  /// Sets the column `title`.
  TodoUpdate title(String value) => assign(
    name: 'title',
    value: pgCheckNotBlank(value: value, field: 'title'),
  );

  /// Sets the column `done`.
  TodoUpdate done(bool value) => assign(name: 'done', value: value);

  /// Sets the column `created_at`.
  TodoUpdate createdAt(DateTime value) => assign(name: 'created_at', value: pgEncodeTimestamptz(value));
}

/// The table `todos`, whose rows are [Todo], keyed by [TodoId]
/// and written from [TodoDraft].
final todoTable = TableClient<Todo, TodoId, TodoWhere, TodoUpdate, TodoDraft>(
  schema: const TableSchema(
    name: 'todos',
    columns: [
      ColumnSchema(
        name: 'id',
        sqlType: 'uuid',
        catalogType: 'uuid',
        isRequired: true,
        isPrimary: true,
        defaultSql: 'scribe_uuidv7()',
      ),
      ColumnSchema(name: 'title', sqlType: 'text', catalogType: 'text', isRequired: true, check: "btrim(title) <> ''"),
      ColumnSchema(name: 'done', sqlType: 'boolean', catalogType: 'boolean', isRequired: true, defaultSql: 'false'),
      ColumnSchema(
        name: 'created_at',
        sqlType: 'timestamptz',
        catalogType: 'timestamp with time zone',
        isRequired: true,
        defaultSql: 'now()',
      ),
    ],
  ),
  read: _$TodoFromJson,
  write: _$TodoDraftToRow,
  columns: TodoWhere.new,
  updates: TodoUpdate.new,
  announcer: todoRealtime.announce,
);

/// The queries of [todoTable] past its owner filter.
extension TodoUnscoped on TableClient<Todo, TodoId, TodoWhere, TodoUpdate, TodoDraft> {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account: a cron, a job, a trigger, or a
  /// route after `requireService` or `requireRole`. On a table that keeps
  /// nothing, it is the conditions on its relations that it lifts.
  TableSession<Todo, TodoId, TodoWhere, TodoUpdate, TodoDraft> unscoped(System system) => pastOwnerFilter(system);
}

/// The changes of [todoTable] sent to the clients that follow them, on
/// `todos` and `todos:<id>`.
final TableRealtime<Todo, TodoWhere> todoRealtime = TableRealtime(
  name: 'todos',
  table: 'todos',
  key: 'id',
  primaryKey: const ['id'],
  read: (filter) => todoTable.where(filter).one(),
  columns: TodoWhere.new,
  isWholeTable: true,
);

/// The realtime topics of [todoTable].
extension TodoRealtime on TableClient<Todo, TodoId, TodoWhere, TodoUpdate, TodoDraft> {
  /// The topic of the changes of this table, which a `Subscription`
  /// returns, narrowed to some rows by `where`: `todos` for every row, `todos:<id>` for the row
  /// [id].
  TableTopic<TodoWhere> topic([TodoId? id]) => todoRealtime.topic(id);

  /// The events of the [topic] of [id], once every change of this
  /// table is captured, for a test.
  Future<Stream<RealtimeEvent>> events([TodoId? id]) => todoRealtime.events(id);

  /// The events of the [topic] of [id] as a socket of [caller]
  /// receives them, for a test.
  Future<Stream<RealtimeEvent>> eventsSeenBy(Caller caller, [TodoId? id]) =>
      todoRealtime.eventsSeenBy(caller: caller, value: id);
}

/// The tables of this project, one static member per table or view it declares, and the members of `DatabaseCapability`
/// the code of the project calls while it serves. `scribe generate` writes this file from the declarations; it is never
/// edited by hand.
abstract final class Database {
  /// The table `todos`, declared by `todos` in `*.alchemy`.
  static final todos = todoTable;

  /// Runs [body] in a transaction, committed when it completes and rolled back when it throws; see
  /// `DatabaseCapability.transaction`.
  static Future<T> transaction<T>(Future<T> Function() body) => DatabaseCapability.transaction(body);

  /// Runs [body] in a `SERIALIZABLE` transaction, run again on a conflict; see `DatabaseCapability.serializable`.
  static Future<T> serializable<T>(Future<T> Function() body) => DatabaseCapability.serializable(body);

  /// Whether the current zone runs inside a transaction.
  static bool get inTransaction => DatabaseCapability.isInTransaction;

  /// Runs [sql] with [parameters] past the owner filter that [system] proves; see `DatabaseCapability.unscopedSql`.
  static Future<List<Row>> unscopedSql(System system, String sql, [List<Object?> parameters = const []]) =>
      DatabaseCapability.unscopedSql(system: system, sql: sql, parameters: parameters);

  /// The last [limit] changes of the row [key] of the audited [table]; see `DatabaseCapability.history`.
  static Future<List<AuditEntry>> history(System system, String table, Object key, {int limit = 1000}) =>
      DatabaseCapability.history(system: system, table: table, key: key, limit: limit);

  /// Removes the rows past their lifetime, and answers how many of each table; see `DatabaseCapability.purgeExpired`.
  static Future<Map<String, int>> purgeExpired(System system, {int batchSize = 1000}) =>
      DatabaseCapability.purgeExpired(system: system, batchSize: batchSize);

  /// The number of rows of the table of [schema] as Postgres last counted them; see `DatabaseCapability.estimatedRows`.
  static Future<int> estimatedRows(System system, TableSchema schema) =>
      DatabaseCapability.estimatedRows(system: system, schema: schema);

  /// Refreshes the materialized [view]; see `DatabaseCapability.refresh`.
  static Future<void> refresh(System system, TableSchema view) =>
      DatabaseCapability.refresh(system: system, view: view);

  /// How many changes of the tables wait for their reactions; see `DatabaseCapability.changeBacklog`.
  static Future<ChangeBacklog> changeBacklog() => DatabaseCapability.changeBacklog();

  /// Gives every failed change its attempts again, and answers how many; see `DatabaseCapability.retryFailedChanges`.
  static Future<int> retryFailedChanges(System system) => DatabaseCapability.retryFailedChanges(system);

  /// Every row the account [ownerId] owns, table by table; see `DatabaseCapability.exportOwner`.
  static Stream<ExportedRow> exportOwner(System system, String ownerId) =>
      DatabaseCapability.exportOwner(system: system, ownerId: ownerId);
}
