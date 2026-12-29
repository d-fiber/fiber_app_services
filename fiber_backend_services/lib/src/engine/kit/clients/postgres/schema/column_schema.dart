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

import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';
import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/foreign_key.dart';
import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/generated.dart';
import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/identity.dart';
import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/layout.dart';
import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/policy_schema.dart';
import 'package:meta/meta.dart';

/// A column of a table as it is declared, written
/// by the generator of `scribe_cli`.
///
/// A column carries more than its type: its nullability, its key, its
/// default, its foreign key, its check, and whether it is encrypted, secret
/// or read by a few. Held in one value, each of these is written once by
/// the generator and read by `TableSchema.createSql`, by the schema check,
/// by the history trigger and by the reads that hide a column.
///
/// It is plain data, with the line of `CREATE TABLE` it implies in
/// [definition]. [sqlType] is what a migration writes and [catalogType]
/// what `format_type` answers for it, so `serial` is created and `integer`
/// is compared. [check], [defaultSql] and [Generated.expression] are SQL
/// from the declaration, copied as they are.
///
/// Nobody writes one by hand: the generated table lists one per field,
/// such as this one:
///
/// ```dart
/// const column = ColumnSchema(
///   name: 'account_id',
///   sqlType: 'uuid',
///   catalogType: 'uuid',
///   isRequired: true,
///   references: ForeignKey(table: '__accounts__', column: 'id', onDelete: OnChange.cascade),
/// );
///
/// column.definition;
/// // "account_id" uuid NOT NULL REFERENCES "__accounts__" ("id") ON DELETE CASCADE
/// ```
@immutable
final class ColumnSchema {
  /// The name of the column, the field's name in `snake_case` unless the
  /// declaration names it with `columnName`.
  final String name;

  /// The type as `CREATE TABLE` writes it, `[]` included for an array, such
  /// as `bigserial` or `varchar(80)[]`.
  final String sqlType;

  /// The type as `format_type` names it, `[]` included for an array, such
  /// as `bigint` for a `bigserial`, which the schema check compares.
  final String catalogType;

  /// Whether the column refuses null, from a field whose Dart type is not
  /// nullable.
  final bool isRequired;

  /// Whether the column is part of the primary key; a key column is
  /// `NOT NULL` by the key, so [definition] does not write it twice.
  final bool isPrimary;

  /// Whether two rows may not hold the same value, a `UNIQUE` constraint
  /// whose index also serves the reads filtered on the column.
  final bool isUnique;

  /// Whether the column leads an index of its own, which
  /// `TableSchema.createSql` creates unless a key or another index already
  /// leads it.
  final bool isIndexed;

  /// The SQL default, such as `now()` or `'draft'`, or null for none.
  final String? defaultSql;

  /// The foreign key to another table, or null for none.
  final ForeignKey? references;

  /// The SQL condition every row must meet, written as a `CHECK` of the
  /// column, or null for none.
  final String? check;

  /// How Postgres computes the column from the others of its row, or null
  /// for a column that is written.
  final Generated? generated;

  /// The identity sequence that numbers the column, or null for none.
  final Identity? identity;

  /// The collation, such as `C`, or null for the default of the database.
  final String? collation;

  /// Whether the value is stored encrypted, which needs the keys of
  /// `DATABASE_ENCRYPTION_KEYS`.
  final bool isEncrypted;

  /// The callers besides the owner, or the members of the group, who read
  /// this column, as a grant of every row; null when every caller who
  /// reads the row reads it.
  final PolicySchema? readers;

  /// The column that holds the blind index of this encrypted column, which
  /// an equality reads, or null when the column is not searchable.
  final String? searchIndex;

  /// Whether the value is a secret, such as the hash of a password, which
  /// no export of the row carries.
  final bool isSecret;

  /// The column [name] of [sqlType], named [catalogType] by Postgres.
  ///
  /// Every flag defaults to false and every other argument to null: a
  /// column that is no key, has no default, no foreign key, no check, and
  /// is read by whoever reads its row.
  const ColumnSchema({
    required this.name,
    required this.sqlType,
    required this.catalogType,
    required this.isRequired,
    this.isPrimary = false,
    this.isUnique = false,
    this.isIndexed = false,
    this.defaultSql,
    this.references,
    this.check,
    this.generated,
    this.identity,
    this.collation,
    this.isEncrypted = false,
    this.isSecret = false,
    this.readers,
    this.searchIndex,
  });

  /// The line `CREATE TABLE` gives this column: its name, type, collation,
  /// identity or generation, `NOT NULL`, `UNIQUE`, default and check, then
  /// its foreign key with each action other than `NO ACTION`.
  ///
  /// A single key column gets `PRIMARY KEY` from `TableSchema.createSql`,
  /// not from this line. Throws an [ArgumentError] when a name is not a
  /// lower-case identifier.
  String get definition => _sql().text();

  /// [definition] without its foreign key, which a temporary copy of the
  /// table takes to have Postgres write the default and the rules of the
  /// model in its own words.
  String get localDefinition => (_sql()..text()).text();

  /// The answer of the kit for this column: its [definition], then its
  /// [localDefinition].
  KitReader _sql() => schemaCall(op: SchemaOp.column, write: (arguments) => writeColumn(arguments, this));
}
