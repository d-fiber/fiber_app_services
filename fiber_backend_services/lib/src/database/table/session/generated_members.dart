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

part of 'table_session.dart';

/// What the generated code of a table calls on it, past the members a
/// route reads.
///
/// `scribe generate` writes, for each table, the typed members a route
/// calls: `unscoped(system)` for a table with a filter to lift, and
/// `updateIfUnchanged(row, values)` and `deleteIfUnchanged(row)` for a table
/// with a version column. Each one is a line over a member of this
/// extension, which the generated file imports from
/// `package:fiber_backend_services/generated.dart`; a route calls the
/// generated member, never this.
///
/// ```dart
/// TableSession<Order, OrderId, OrderWhere, OrderUpdate, OrderDraft> unscoped(System system) =>
///     pastOwnerFilter(system);
/// ```
extension GeneratedTableClientExtension<
  T extends JsonModel,
  K extends Object,
  W extends Where<W>,
  U extends Updates<U>,
  D extends Object
>
    on TableClient<T, K, W, U, D> {
  /// The queries of this table without the owner filter, for code that
  /// [system] proves serves no account.
  TableSession<T, K, W, U, D> pastOwnerFilter(System system) => withoutOwnerFilter(system);

  /// Sets the values [values] writes on the row of key [key] when its
  /// version column still holds [version], and answers the row as stored;
  /// a `conflict` failure when the row changed or was deleted since.
  ///
  /// Throws a [TypeError] on a table without a version column.
  Future<WriteResult<T>> updateAtVersion({required K key, required int version, required U Function(U o) values}) =>
      TableSession(this)._updateAtVersion(key: key, version: version, values: values);

  /// Deletes the row of key [key] when its version column still holds
  /// [version]; a `conflict` failure when it changed or was deleted since.
  ///
  /// Throws a [TypeError] on a table without a version column.
  Future<WriteResult<void>> deleteAtVersion({required K key, required int version}) =>
      TableSession(this)._deleteAtVersion(key: key, version: version);
}

/// What the generated code of a table calls on one of its sessions: the
/// writes that check the version of a row, as [GeneratedTableClientExtension] does
/// on the table.
///
/// ```dart
/// Future<WriteResult<Note>> updateIfUnchanged(Note row, NoteUpdate Function(NoteUpdate o) values) =>
///     updateAtVersion(key: row.id, version: row.version, values: values);
/// ```
extension GeneratedTableSessionExtension<
  T extends JsonModel,
  K extends Object,
  W extends Where<W>,
  U extends Updates<U>,
  D extends Object
>
    on TableSession<T, K, W, U, D> {
  /// Sets the values [values] writes on the row of key [key] when its
  /// version column still holds [version], and answers the row as stored;
  /// a `conflict` failure when the row changed or was deleted since.
  ///
  /// Throws a [TypeError] on a table without a version column.
  Future<WriteResult<T>> updateAtVersion({required K key, required int version, required U Function(U o) values}) =>
      _updateAtVersion(key: key, version: version, values: values);

  /// Deletes the row of key [key] when its version column still holds
  /// [version]; a `conflict` failure when it changed or was deleted since.
  ///
  /// Throws a [TypeError] on a table without a version column.
  Future<WriteResult<void>> deleteAtVersion({required K key, required int version}) =>
      _deleteAtVersion(key: key, version: version);
}
