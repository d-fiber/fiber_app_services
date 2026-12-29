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

part of '../table_session.dart';

/// The inserts of a [TableSession]: one row, several in one statement,
/// those whose key is free, and an import in batches.
///
/// Each one checks the values against their columns before anything is
/// sent, and claims each row for the scope of the session, so that a row
/// never lands among the rows of another owner.
base mixin _RowInserts<
  T extends JsonModel,
  K extends Object,
  W extends Where<W>,
  U extends Updates<U>,
  D extends Object
>
    on _TableAccess<T, K, W, U, D> {
  /// Writes [value] as a new row, and answers the row as stored.
  ///
  /// A caller writing into an owned table owns the row: an owner column left
  /// empty is filled with the caller, and one naming someone else is a
  /// `denied` failure.
  ///
  /// ```dart
  /// await orderTable.insert(OrderDraft(id: OrderId(Identifier.next()), status: 'open', total: 1200));
  /// ```
  Future<WriteResult<T>> insert(D value) async => (await _insert([value])).map((rows) => rows.single);

  /// The rows of [values] whose key, or a unique value, no row holds yet,
  /// written, the others passed over: `all.insertMissing`.
  Future<WriteResult<List<T>>> _insertMissing(List<D> values) => _insert(values, conflict: InsertConflict.ignore);

  /// Every row of [values] written [batchSize] at a time, all or none:
  /// `all.import`.
  ///
  /// Throws an [ArgumentError] for a [batchSize] out of 1 to
  /// [TableSession.maxBatch].
  Future<WriteResult<int>> _import(Iterable<D> values, int batchSize) async {
    if (batchSize < 1 || batchSize > TableSession.maxBatch) {
      throw ArgumentError.value(
        batchSize,
        'batchSize',
        'must be 1 to ${TableSession.maxBatch}',
      );
    }
    try {
      return await Postgres.transaction(() async {
        var total = 0;
        final batch = <D>[];
        Future<void> flush() async {
          if (batch.isEmpty) return;
          total += _accepted(
            await _insertRows(
              values: List.of(batch),
              conflict: InsertConflict.fail,
              answer: (result) => result.affectedRows,
            ),
          );
          batch.clear();
        }

        for (final value in values) {
          batch.add(value);
          if (batch.length == batchSize) await flush();
        }
        await flush();
        return Written(total);
      });
    } on _Refused catch (refused) {
      return Rejected(refused.refusal);
    }
  }

  /// Writes [values] as new rows in one statement, doing [conflict] with a
  /// row whose key or unique value is taken, and answers the rows as
  /// stored.
  Future<WriteResult<List<T>>> _insert(
    List<D> values, {
    InsertConflict conflict = InsertConflict.fail,
  }) async {
    if (values.isEmpty) return const Written([]);
    return _insertRows(
      values: values,
      conflict: conflict,
      answer: (result) => result.map(read).toList(),
      returning: ' RETURNING ${rowExpression()} AS row',
    );
  }

  /// Writes [values] as new rows, doing [conflict] with a row whose key or
  /// unique value is taken, and answers what [answer] reads of the result
  /// of the statement, which ends with [returning]; the refusal of a value
  /// its column cannot hold, or of a row the caller may not write.
  ///
  /// Throws an [ArgumentError] past [TableSession.maxBatch] values.
  Future<WriteResult<R>> _insertRows<R>({
    required List<D> values,
    required InsertConflict conflict,
    required R Function(PostgresAnswer result) answer,
    String returning = '',
  }) async {
    refuseView();
    _requireBatch(length: values.length, name: 'values');
    final rows = <Map<String, Object?>>[];
    for (final value in values) {
      switch (_claimedRow(value)) {
        case Written(value: final row):
          rows.add(row);
        case Rejected(:final refusal):
          return Rejected(refusal);
      }
    }
    return _runWritten(
      written: table.access.insert(caller, isUnscoped: system != null, conflict: conflict, columns: _set(rows)),
      values: [TableSession.encodeJson(rows)],
      answer: answer,
      returning: returning,
    );
  }
}

/// The value of [result], a part of a write of several statements, or a
/// [_Refused] that rolls the whole write back when it was refused.
T _accepted<T>(WriteResult<T> result) => switch (result) {
  Written(:final value) => value,
  Rejected(:final refusal) => throw _Refused(refusal),
};
