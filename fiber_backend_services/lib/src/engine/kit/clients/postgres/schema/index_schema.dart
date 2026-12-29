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
import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/layout.dart';
import 'package:meta/meta.dart';

/// An index a table declares, written by the generator of
/// `scribe_cli` from its `indexes` or its `unique`.
///
/// The indexes that the Postgres driver adds on its own lead with a single column,
/// the owner, a reference or a column declared indexed. A read that filters
/// on two columns, sorts descending, or concerns only some rows needs an
/// index the declaration names, or Postgres scans the table.
///
/// It holds the columns in order, each ascending or descending, whether the
/// index is unique, and the condition of a partial index. [createSql]
/// writes the statement, and `Postgres.verify` creates the same index under
/// another name on a temporary copy of the table, then looks for its shape
/// among the indexes the table holds.
///
/// The generated code lists it in `TableSchema.indexes`:
///
/// ```dart
/// const index = IndexSchema(columns: [IndexColumn(name: 'owner_id'), IndexColumn(name: 'created_at', isDescending: true)]);
///
/// index.createSql('orders');
/// // CREATE INDEX "orders_owner_id_created_at" ON "orders" ("owner_id", "created_at" DESC);
/// ```
@immutable
final class IndexSchema {
  /// The columns, in order, each with whether it is descending; never
  /// empty, since the first one is the column the index leads.
  final List<IndexColumn> columns;

  /// Whether two rows may not hold the same values, among the rows of
  /// [where] when it is given.
  final bool isUnique;

  /// The SQL condition of the rows it holds, such as
  /// `"deleted_at" IS NULL`, or null for all.
  final String? where;

  /// The index of [columns], each ascending or descending, over the
  /// rows that meet [where] when given, unique when [isUnique].
  const IndexSchema({required this.columns, this.isUnique = false, this.where});

  /// The name of the index on [table]: the table and its columns, cut to
  /// the 63 bytes of a Postgres name with a hash of the whole kept.
  ///
  /// Throws an [ArgumentError] when [table] or a column is not a lower-case
  /// identifier.
  String nameOn(String table) => _sql(table: table, name: null).text();

  /// The statement that creates this index on [table], named [name], or
  /// [nameOn] of [table] when [name] is null.
  ///
  /// Throws an [ArgumentError] when a name is not a lower-case identifier.
  String createSql(String table, {String? name}) => (_sql(table: table, name: name)..text()).text();

  /// The answer of the kit for this index on [table], named [name]: its
  /// [nameOn], then its [createSql].
  KitReader _sql({required String table, required String? name}) => schemaCall(
    op: SchemaOp.index,
    write: (arguments) {
      writeIndex(arguments, this);
      arguments
        ..text(table)
        ..optionalText(name);
    },
  );
}

/// A column of an [IndexSchema]: its [name] and whether the index sorts it
/// descending.
///
/// ```dart
/// const newest = IndexColumn(name: 'created_at', isDescending: true);
/// ```
@immutable
final class IndexColumn {
  /// The name of the column.
  final String name;

  /// Whether the index sorts the column descending.
  final bool isDescending;

  /// The column [name], descending when [isDescending].
  const IndexColumn({required this.name, this.isDescending = false});
}
