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

part of 'query.dart';

/// Every row of a table the caller may reach, the step a table gives by
/// `all`: it reads and narrows as a [Query] does, and writes several rows
/// at once.
///
/// The writes of a list go here, so that the name of the operation stays
/// one verb and the selector says how many rows it touches: `all.insert`,
/// `all.save`, `all.update`, `all.insertMissing` and `all.import`, beside
/// `insert` and `save` of one row on the table.
///
/// ```dart
/// final count = await orderTable.all.count();
/// await tagTable.all.save([
///   TagDraft(id: TagId('a'), label: 'new'),
///   TagDraft(id: TagId('b'), label: 'sale'),
/// ]);
/// ```
final class AllRows<T extends JsonModel, K extends Object, W extends Where<W>, U extends Updates<U>, D extends Object>
    extends Query<T, W, U> {
  final Future<WriteResult<List<T>>> Function(List<D> values) _insert;
  final Future<WriteResult<List<T>>> Function(List<D> values) _save;
  final Future<WriteResult<int>> Function(List<KeyedUpdate<K, U>> changes) _update;
  final Future<WriteResult<List<T>>> Function(List<D> values) _insertMissing;
  final Future<WriteResult<int>> Function(Iterable<D> values, int batchSize) _import;

  /// Every row of `session`, written through the functions of the session:
  /// `insert`, `save`, `update`, `insertMissing` and `import`.
  @internal
  AllRows({
    required TableSession<T, K, W, U, D> session,
    required this._insert,
    required this._save,
    required this._update,
    required this._insertMissing,
    required this._import,
  }) : super._(_QueryState(session: session));

  /// Writes [values] as new rows in one statement, all or none, and answers
  /// the rows as stored.
  ///
  /// A value its column cannot hold, a text longer than its `varchar`, is
  /// an `invalid` failure naming the field, before anything is sent.
  ///
  /// A column the generated writer leaves out is not written, so that its
  /// default applies: a null field whose column has a default, a serial,
  /// an identity or a generated column. A key present with null writes
  /// NULL. Every value must write the same columns.
  ///
  /// ```dart
  /// final rows = await tagTable.all.insert(drafts);
  /// ```
  ///
  /// Throws an [ArgumentError] past [TableSession.maxBatch] values, or for
  /// values that write different columns.
  Future<WriteResult<List<T>>> insert(List<D> values) => _insert(values);

  /// Writes [values], replacing the rows with the same key, all or none,
  /// and answers the rows as stored.
  ///
  /// A row of another owner under one of the keys is a `denied` failure
  /// that writes nothing, never a row taken from its owner.
  ///
  /// ```dart
  /// await tagTable.all.save(drafts);
  /// ```
  ///
  /// Throws an [ArgumentError] past [TableSession.maxBatch] values.
  Future<WriteResult<List<T>>> save(List<D> values) => _save(values);

  /// Sets on each row of key `K` the values its function writes, every row
  /// in one statement, and answers how many rows changed.
  ///
  /// ```dart
  /// await orderTable.all.update([
  ///   KeyedUpdate(key: first.id, values: (o) => o.status('shipped')),
  ///   KeyedUpdate(key: second.id, values: (o) => o.status('cancelled')),
  /// ]);
  /// ```
  ///
  /// Every function sets the same columns, and none adds to one: the rows
  /// travel as one list. The owner filter keeps the rows of others out, and
  /// a key that names no row it lets through is passed over.
  ///
  /// Throws an [ArgumentError] past [TableSession.maxBatch] rows, for
  /// functions that set different columns, or for one that sets none or adds
  /// to one.
  Future<WriteResult<int>> update(List<KeyedUpdate<K, U>> changes) => _update(changes);

  /// Writes the rows of [values] whose key, or a unique value, no row holds
  /// yet, and answers those written; the others are passed over.
  ///
  /// ```dart
  /// final added = await tagTable.all.insertMissing(drafts); // the new tags only
  /// ```
  ///
  /// It is `INSERT ... ON CONFLICT DO NOTHING`: a row another caller holds,
  /// past the owner filter, is passed over as well, never replaced.
  Future<WriteResult<List<T>>> insertMissing(List<D> values) => _insertMissing(values);

  /// Writes every row of [values], [batchSize] at a time, all or none, and
  /// answers how many it wrote.
  ///
  /// ```dart
  /// final imported = await productTable.all.import(values: parseCsv(file));
  /// ```
  ///
  /// For an import of more rows than [insert] takes: each batch is one
  /// statement whose rows travel as one JSON parameter, and every batch runs
  /// in one transaction, so a refused row writes nothing. The rows written
  /// are not read back. `COPY`, faster still, is not offered by the driver.
  ///
  /// Throws an [ArgumentError] for a [batchSize] out of 1 to
  /// [TableSession.maxBatch].
  Future<WriteResult<int>> import({required Iterable<D> values, int batchSize = TableSession.maxBatch}) =>
      _import(values, batchSize);
}

/// The one row of a table kept under a key, the selection `key(id)` gives:
/// nothing runs until an operation is called.
///
/// A selection can be kept and used twice, as the row under its key:
///
/// ```dart
/// final order = orderTable.key(OrderId(id));
/// final row = await order.get(); // null when there is none
/// await order.update((o) => o.status('shipped'));
/// await order.delete();
/// ```
///
/// It reaches the row as any query of its table does: under the owner
/// filter of the caller, or past it on an `unscoped` session, and leaving
/// out a row marked deleted.
final class KeyQuery<T extends JsonModel, W extends Where<W>, U extends Updates<U>> {
  /// The query of the row.
  final FilteredQuery<T, W, U> _row;

  /// The key the row is kept under.
  final Object? _key;

  /// The row `row` reads, kept under the key `key`, which the error of
  /// [require] names.
  @internal
  KeyQuery({required this._row, required this._key});

  /// The row, or `null` when none is kept under the key or the caller may
  /// not reach it.
  Future<T?> get() => _row.one();

  /// The row, or a [StateError] that names the key when there is none.
  Future<T> require() async =>
      await _row.one() ?? (throw StateError('No row of ${_row._session.table.schema.name} is kept under $_key.'));

  /// Whether a row is kept under the key that the caller may reach.
  Future<bool> exists() => _row.exists();

  /// Sets the values [values] writes on the row, and answers how many rows
  /// changed: 1, or 0 when there is none.
  ///
  /// ```dart
  /// await orderTable.key(id).update((o) => o.status('shipped'));
  /// ```
  ///
  /// Throws an [ArgumentError] when [values] sets no column.
  Future<WriteResult<int>> update(U Function(U o) values) => _row.update(values);

  /// Deletes the row, and answers how many were deleted: 1, or 0 when
  /// there is none.
  ///
  /// On a table with a `deletedAt` column, the row is marked deleted, and
  /// [restore] gives it back.
  Future<WriteResult<int>> delete() => _row.delete();

  /// Gives back the row when it was marked deleted, and answers how many:
  /// 1, or 0; nothing on a table without a `deletedAt` column.
  Future<WriteResult<int>> restore() => _row.restore();

  /// Removes the row from the table for good, marked deleted or not, and
  /// answers how many were removed.
  Future<WriteResult<int>> purge() => _row.withDeleted().purge();
}

/// The one row of a table whose unique column holds a value, the selection
/// `column(pick).unique(value)` gives, and the generated lookup of a unique
/// column, such as `credentialId(id)`, returns.
///
/// It reads and writes as a [KeyQuery] does, and also [save]s a draft in
/// place of the row that holds the same value.
///
/// ```dart
/// final passkey = await passkeyTable.credentialId(id).get();
/// await passkeyTable.credentialId(draft.credentialId).save(draft);
/// ```
final class UniqueQuery<T extends JsonModel, W extends Where<W>, U extends Updates<U>, D extends Object>
    extends KeyQuery<T, W, U> {
  final Future<WriteResult<T>> Function(D value) _save;

  /// The row `row` reads, kept under the value `key` of its unique column,
  /// written by [save].
  @internal
  UniqueQuery({required super.row, required super.key, required this._save});

  /// Writes [value], replacing the row whose unique column holds the same
  /// value, which keeps its key; every other column it writes replaces the
  /// stored one. Answers the row as stored.
  ///
  /// The value of the column is read from [value], not from the selection:
  /// the generated lookup is called with the value of the draft,
  /// `credentialId(draft.credentialId).save(draft)`.
  Future<WriteResult<T>> save(D value) => _save(value);
}

/// A column of a table, the step `column(pick)` gives, from which the rows
/// that hold some of its values are selected.
///
/// ```dart
/// final paid = await orderTable.column((o) => o.status).among(['paid', 'shipped']).get();
/// final perStatus = await orderTable.column((o) => o.status).among(['paid', 'shipped']).counts();
/// ```
final class ColumnRows<T extends JsonModel, W extends Where<W>, U extends Updates<U>, D extends Object, V> {
  final Query<T, W, U> _all;
  final Field<W, V> _field;
  final Future<WriteResult<T>> Function(String column, D value) _save;

  /// The column `field` of the rows `all` reaches, whose unique rows
  /// `save` writes.
  @internal
  ColumnRows({required this._all, required this._field, required this._save});

  /// The rows whose column holds one of [values]; none for an empty list.
  ///
  /// Throws an [ArgumentError] past `Field.maxInValues` values.
  AmongQuery<T, W, U> among(Iterable<V> values) {
    final condition = _field.isIn(values).conditions.single;
    return AmongQuery._(
      _all._state.copyWith(
        condition: _and(current: _all._condition, added: [condition]),
      ),
      _field.name,
    );
  }

  /// The one row whose column holds [value], for a column declared
  /// `unique`; its `save` replaces that row.
  UniqueQuery<T, W, U, D> unique(V value) {
    final condition = _field.eq(value).conditions.single;
    return UniqueQuery(
      row: FilteredQuery._(
        _all._state.copyWith(
          condition: _and(current: _all._condition, added: [condition]),
        ),
      ),
      key: value,
      save: (draft) => _save(_field.name, draft),
    );
  }
}

/// The rows of a table whose column holds one of some values, the step
/// `column(pick).among(values)` gives: a [FilteredQuery] that also counts
/// the rows of each value.
final class AmongQuery<T extends JsonModel, W extends Where<W>, U extends Updates<U>> extends FilteredQuery<T, W, U> {
  /// The column the values are chosen on.
  final String _column;

  /// The rows [state] holds, chosen on [_column].
  const AmongQuery._(super.state, this._column) : super._();

  /// How many rows hold each of the values, by value; a value no row holds
  /// is left out.
  ///
  /// One `count(*)` grouped by the column, such as the number of orders of
  /// each customer of a page.
  Future<Map<Object?, int>> counts() async {
    final rows = await _read(QueryCounts(_column));
    return {for (final row in rows) row[0]: row[1]! as int};
  }
}
