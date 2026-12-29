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

import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/column_schema.dart';
import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/foreign_key.dart';
import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/index_schema.dart';
import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/layout.dart';
import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/membership_schema.dart';
import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/policy_schema.dart';
import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/soft_cascade.dart';
import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/type_schema.dart';
import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/view_schema.dart';
import 'package:meta/meta.dart';

/// A table as it is declared, written by the
/// generator of `scribe_cli`, which `Postgres.verify` compares with the
/// database and which writes the statements that create it.
///
/// The declaration is the single description of a table. Without a schema
/// read from it, the columns, keys, indexes and row-level security would be
/// written a second time by hand in each migration, and nothing would
/// notice the day the two drift apart. With it, `Postgres.verify` refuses
/// to start on a database that differs from the declarations, and prints
/// the SQL that would close each difference. It is the only form the
/// schema takes at run time: nothing reads the declaration itself once the
/// server is compiled.
///
/// It is plain data, built at compile time by the generated code. The SQL
/// it implies is written by the kit of `fiber_scribe_core`, the same for every
/// language a project is written in: [createSql] for a migration,
/// [rowSecuritySql] for the policies of an owned, shared or granted table,
/// [auditSql] for the history trigger, and [softCascades] for the soft
/// deletes carried to referencing tables. The facts and the statements
/// that do not depend on an argument are asked for once, at the first
/// read of one of them, and kept for the life of the schema, so that a
/// query that reads [readableSql] or [primaryKey] does not call the kit.
/// Every name is quoted as a lower-case identifier, and the first read
/// throws an [ArgumentError] on a name that is not one. The conditions it
/// carries ([checks], the `where` of an index, the query of a [view]) are
/// SQL the declaration wrote, copied as they are.
///
/// Nobody writes one by hand: the generator of `scribe_cli` passes it to the
/// generated `TableClient`, and the generated server registers every one
/// with the migrations of the project. A small one reads:
///
/// ```dart
/// const schema = TableSchema(name: 'notes', columns: [
///   ColumnSchema(
///     name: 'id',
///     sqlType: 'uuid',
///     catalogType: 'uuid',
///     isRequired: true,
///     primary: true,
///   ),
///   ColumnSchema(
///     name: 'owner_id',
///     sqlType: 'uuid',
///     catalogType: 'uuid',
///     isRequired: true,
///   ),
/// ], owner: 'owner_id');
///
/// print(schema.createSql); // CREATE TABLE "notes" (...), its index, its policy
/// ```
@immutable
final class TableSchema {
  /// The name of the table or view, as Postgres knows it, unquoted.
  final String name;

  /// The columns, in the order of the declaration, which is the
  /// order `CREATE TABLE` writes them in.
  final List<ColumnSchema> columns;

  /// The enums its columns use, created by [createSql] before the table.
  final List<EnumSchema> enums;

  /// The composite types its columns use, created by [createSql] before the
  /// table.
  final List<CompositeSchema> composites;

  /// The column holding the account a row belongs to, or null for a table
  /// that belongs to no one, which has no row-level security.
  final String? owner;

  /// How the rows are shared among the members of a group, or null for a
  /// table that is not shared; never set with [owner].
  final MembershipSchema? members;

  /// The indexes of several columns, or partial, the declaration lists.
  final List<IndexSchema> indexes;

  /// The grants of rows to callers other than their owner the declaration
  /// lists.
  final List<PolicySchema> policies;

  /// The foreign keys of several columns the declaration lists.
  final List<CompositeForeignKey> foreignKeys;

  /// The SQL conditions of the rules between several columns the
  /// declaration lists, each a `CHECK` of the table, such as
  /// `"starts_at" < "ends_at"`.
  final List<String> checks;

  /// The rows that may not overlap, each the columns compared for equality
  /// and the range column compared for overlap.
  ///
  /// `ExclusionSchema('slot', columns: ['room_id'])` refuses two bookings
  /// of one room whose slots overlap; an empty list of columns refuses any
  /// two overlapping rows.
  final List<ExclusionSchema> exclusions;

  /// The query of the view this schema describes, or null for a table.
  final ViewSchema? view;

  /// Whether a trigger writes the history of each row to `__audit__`, from
  /// the `audited` of the declaration.
  final bool isAudited;

  /// How long a change of a row stays in the history, or null for good.
  ///
  /// `Postgres.purgeExpired` removes the older lines of `__audit__`; without
  /// its cron, nothing does.
  final Duration? auditKeep;

  /// The column a row expires from and how long it lives past it, or null
  /// for rows that never expire.
  ///
  /// `Postgres.purgeExpired` deletes the rows whose column is older than
  /// the duration; a row whose column is null never expires.
  final ExpirySchema? expiry;

  /// The column that counts the writes of a row, which every update scribe
  /// writes adds one to, or null.
  final String? version;

  /// The column every update scribe writes sets to `now()`, or null.
  final String? changedAt;

  /// The column that marks a row deleted, which reads and updates leave
  /// out, or null for a table whose deletes remove the row.
  final String? deletedAt;

  /// The name of the policy that keeps an owned or shared table to the rows
  /// its caller reaches; on a shared table with roles, `owner_scope_write`
  /// is the policy of its writes.
  static const String policy = 'owner_scope';

  /// The table [name] of [columns], using [enums] and [composites].
  ///
  /// Every other argument is optional and describes nothing when left out:
  /// no owner, no group, no index, policy, key, check or exclusion beyond
  /// those of the columns, a table rather than a view, no history, no expiry.
  const TableSchema({
    required this.name,
    required this.columns,
    this.enums = const [],
    this.composites = const [],
    this.owner,
    this.members,
    this.indexes = const [],
    this.policies = const [],
    this.foreignKeys = const [],
    this.checks = const [],
    this.exclusions = const [],
    this.view,
    this.isAudited = false,
    this.auditKeep,
    this.expiry,
    this.version,
    this.changedAt,
    this.deletedAt,
  });

  /// The name of the policy [index] of [policies] in Postgres, counted from
  /// one.
  ///
  /// ```dart
  /// TableSchema.grantName(0); // 'grant_1'
  /// ```
  static String grantName(int index) => 'grant_${index + 1}';

  /// The constraints of [exclusions], as lines of `CREATE TABLE`, each an
  /// `EXCLUDE USING gist`: `("room_id" WITH =, "slot" WITH &&)`.
  List<String> get exclusionSql => _sheet.exclusions;

  /// The name of the trigger that writes the history of this table,
  /// `<table>_audit` cut to the 63 bytes of a Postgres name.
  String get auditTrigger => _sheet.auditTrigger;

  /// The arguments of the history function: the key columns, then each
  /// secret column, which the function leaves out of the history.
  List<String> get auditArguments => _sheet.auditArguments;

  /// The call of the history function, as the trigger writes it, which the
  /// audit check finds at the end of the trigger Postgres holds:
  /// `__audit_row__('id', 'password_hash')`.
  String get auditCall => _sheet.auditCall;

  /// The statement that creates the trigger that writes the history of
  /// this table, after each insert, update and delete of a row.
  String get auditSql => _sheet.auditSql;

  /// The names of the columns of the primary key, in the order of the
  /// columns; empty for a view without a key.
  List<String> get primaryKey => _sheet.primaryKey;

  /// The `numeric` columns, which every read takes as text rather than as
  /// a JSON number, so that no digit is lost.
  List<String> get textColumns => _sheet.textColumns;

  /// Whether the rows of this table are kept from some callers: it has an
  /// owner, is shared, declares policies, or is a materialized view, which
  /// Postgres reads without row-level security.
  ///
  /// A guarded table runs each statement with the settings of the caller,
  /// and makes `Postgres.verify` check that the server's role does not
  /// bypass row-level security.
  bool get isGuarded => _sheet.isGuarded;

  /// The column a read is filtered on, the owner or the group, or null for
  /// a table that belongs to no one.
  String? get scopeColumn => _sheet.scopeColumn;

  /// The columns that lead an index for the reads that filter on them: the
  /// owner or the group, the ones declared indexed, each one that
  /// references another table, which `include` and a cascade read by, and
  /// the column of [expiry], which `Postgres.purgeExpired` deletes by; none
  /// for a view.
  List<String> get leadingColumns => _sheet.leadingColumns;

  /// The soft cascades of this table: one per column that references a
  /// table that deletes softly, with a delete that cascades, when this
  /// table deletes softly too.
  List<SoftCascade> get softCascades => _sheet.softCascades;

  /// The SQL condition under which the caller of the statement reads
  /// [column], whose readers are limited: code past the owner filter, the
  /// owner of the row or a member of its group, or one of the readers.
  ///
  /// A read wraps the value in `CASE WHEN` this condition, so another
  /// caller receives null. Throws a [RangeError] when [column] is not one
  /// of [columns], and a [TypeError] when it has no [ColumnSchema.readers].
  String readableSql(ColumnSchema column) => _sheet.readable[columns.indexOf(column)]!;

  /// The statement that creates the index [column] leads, named
  /// `<table>_<column>` cut to 63 bytes; partial, `WHERE "deleted_at" IS NOT
  /// NULL`, for the nullable column of [expiry] when no other read filters
  /// on it, since only the rows where it is set can expire and the purge
  /// compares the column with a date.
  ///
  /// ```dart
  /// // CREATE INDEX "notes_owner_id" ON "notes" ("owner_id");
  /// // CREATE INDEX "teams_deleted_at" ON "teams" ("deleted_at") WHERE "deleted_at" IS NOT NULL;
  /// ```
  String ownerIndexSql(String column) => schemaCall(
    op: SchemaOp.ownerIndex,
    write:
        (
          arguments,
        ) {
          writeTable(arguments: arguments, table: this);
          arguments.text(column);
        },
  ).text();

  /// The statements that put the row-level security of an owned or shared
  /// table on [table], the table of this schema or a copy of it; empty for
  /// a table that belongs to no one and for a view.
  ///
  /// The policy lets a row through when the setting `fiber.scope` is
  /// `system`, or when the owner column equals `fiber.owner`, or, for a
  /// shared table, when the group is one `fiber.owner` is a member of; both
  /// settings are set by the Postgres driver for the transaction of each
  /// statement. `fiber.owner` is cast to the type of the column it is
  /// compared with, so the index of the owner or of the member serves the
  /// policy. `FORCE` applies it to the owner of the table too, the role the
  /// server connects as. Each policy of the schema is one more permissive
  /// policy, `grant_1` onward, which Postgres adds to the first with an OR.
  ///
  /// ```dart
  /// // CREATE POLICY owner_scope ON "notes" USING (current_setting('fiber.scope', true) = 'system'
  /// //   OR "owner_id" = nullif(current_setting('fiber.owner', true), '')::uuid) WITH CHECK (...);
  /// ```
  String rowSecuritySql([String? table]) =>
      table == null ? _sheet.rowSecurity : _rowSecuritySql(table: table, isText: false);

  /// The statements of [rowSecuritySql] on [table] with the owner or the
  /// member compared as text, the policies of a database migrated before
  /// the comparison in the type of the column.
  ///
  /// `Postgres.verify` puts them on a copy of the table to recognize such a
  /// database, which it accepts with a warning rather than stopping its
  /// server: the policies keep the same rows, only through a scan of the
  /// table.
  String textRowSecuritySql(String table) => _rowSecuritySql(table: table, isText: true);

  /// The statements that create the types this table uses, then the table,
  /// to copy into a migration; for a view, the view and, materialized with
  /// a key, the unique index `<view>_key` that lets it refresh without
  /// locking reads.
  ///
  /// After the table come, in order: the indexes of the leading columns
  /// that nothing else leads, the declared indexes, the soft cascades, the
  /// history trigger when audited, and the row-level security when
  /// guarded. The statements are separated by newlines and each ends with
  /// a semicolon; they create, and never drop or alter.
  String get createSql => _sheet.create;

  /// The statements of [rowSecuritySql] on [table], a quoted name, with the
  /// owner or the member compared as text when [isText].
  String _rowSecuritySql({required String table, required bool isText}) => schemaCall(
    op: SchemaOp.rowSecurity,
    write: (arguments) {
      writeTable(arguments: arguments, table: this);
      arguments
        ..optionalText(table)
        ..u8(isText ? 1 : 0);
    },
  ).text();

  /// What the kit gives for this schema, asked for at its first read.
  _Sheet get _sheet => _sheets[this] ??= _Sheet.of(this);
}

/// The facts and the statements of each schema read so far.
///
/// A schema is constant data that lives as long as the program, so what it
/// implies is kept beside it rather than asked for again at each query.
final Expando<_Sheet> _sheets = Expando('the SQL of a TableSchema');

/// What the kit gives for a [TableSchema], in the layout of
/// `SCHEMA_TABLE`.
final class _Sheet {
  /// [TableSchema.createSql].
  final String create;

  /// [TableSchema.auditTrigger].
  final String auditTrigger;

  /// [TableSchema.auditCall].
  final String auditCall;

  /// [TableSchema.auditSql].
  final String auditSql;

  /// [TableSchema.auditArguments].
  final List<String> auditArguments;

  /// [TableSchema.rowSecuritySql] on the table itself.
  final String rowSecurity;

  /// [TableSchema.exclusionSql].
  final List<String> exclusions;

  /// [TableSchema.primaryKey].
  final List<String> primaryKey;

  /// [TableSchema.textColumns].
  final List<String> textColumns;

  /// [TableSchema.isGuarded].
  final bool isGuarded;

  /// [TableSchema.scopeColumn].
  final String? scopeColumn;

  /// [TableSchema.leadingColumns].
  final List<String> leadingColumns;

  /// [TableSchema.readableSql] of each column, in their order, null for a
  /// column every reader of its row reads.
  final List<String?> readable;

  /// [TableSchema.softCascades].
  final List<SoftCascade> softCascades;

  /// The sheet the kit writes for [schema].
  factory _Sheet.of(TableSchema schema) {
    final answer = schemaCall(
      op: SchemaOp.table,
      write: (arguments) => writeTable(arguments: arguments, table: schema),
    );
    return _Sheet._(
      create: answer.text(),
      auditTrigger: answer.text(),
      auditCall: answer.text(),
      auditSql: answer.text(),
      auditArguments: answer.texts(),
      rowSecurity: answer.text(),
      exclusions: answer.texts(),
      primaryKey: answer.texts(),
      textColumns: answer.texts(),
      isGuarded: answer.boolean(),
      scopeColumn: answer.optionalText(),
      leadingColumns: answer.texts(),
      readable: [
        for (var count = answer.u32(); count > 0; count--) answer.optionalText(),
      ],
      softCascades: [
        for (var count = answer.u32(); count > 0; count--) readSoftCascade(answer),
      ],
    );
  }

  /// A sheet of the values the kit gave.
  const _Sheet._({
    required this.create,
    required this.auditTrigger,
    required this.auditCall,
    required this.auditSql,
    required this.auditArguments,
    required this.rowSecurity,
    required this.exclusions,
    required this.primaryKey,
    required this.textColumns,
    required this.isGuarded,
    required this.scopeColumn,
    required this.leadingColumns,
    required this.readable,
    required this.softCascades,
  });
}

/// Rows of a table that may not overlap: the [columns] compared for
/// equality and the [range] column compared for overlap, which
/// `TableSchema.createSql` writes as an `EXCLUDE` constraint.
///
/// The generated code lists it in `TableSchema.exclusions`:
///
/// ```dart
/// const ExclusionSchema(range: 'slot', columns: ['room_id']); // one room, slots apart
/// ```
@immutable
final class ExclusionSchema {
  /// The range column compared for overlap.
  final String range;

  /// The columns compared for equality; empty to refuse any two
  /// overlapping rows.
  final List<String> columns;

  /// The rows whose [range] overlaps, among those equal on [columns].
  const ExclusionSchema({required this.range, this.columns = const []});
}

/// When the rows of a table expire: the [column] a row expires from and
/// how long it lives past it, [after].
///
/// `Postgres.purgeExpired` deletes the rows whose column is older than
/// [after]; a row whose column is null never expires. The generated code
/// sets it in `TableSchema.expiry`:
///
/// ```dart
/// const ExpirySchema(column: 'created_at', after: Duration(days: 30));
/// ```
@immutable
final class ExpirySchema {
  /// The column a row expires from.
  final String column;

  /// How long a row lives past its column.
  final Duration after;

  /// The rows that expire [after] the time of [column].
  const ExpirySchema({required this.column, required this.after});
}
