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

import 'package:fiber_app_services/gen/database/preferences.tables.g.dart';
import 'package:fiber_app_services/src/preferences/storage/database/stored_preference.dart';
import 'package:fiber_database/fiber_database.dart';

/// Every read and write of the table `preferences_values`, whose rows keep
/// one JSON text under each key of a preference.
///
/// The preferences never write SQL and never reach the generated tables:
/// they go through this class, so the shape of the table lives in one
/// place. A test that checks what the database keeps sets one up on a
/// database in memory and reads the rows back:
///
/// ```dart
/// await Database.initialize(isInMemory: true);
/// final dao = await PreferencesDao.initialize();
/// dao.save(const StoredPreference(key: 'theme', value: '"dark"'));
/// dao.key('theme').get()?.value; // "dark"
/// dao.all.delete();
/// await dao.dispose();
/// ```
///
/// Every read and write is synchronous, as the database is: a read returns
/// its rows at once. One used after [dispose] throws a
/// `NotInitializedError`.
final class PreferencesDao {
  final PreferencesTables _tables;

  const PreferencesDao._(this._tables);

  /// The DAO of the table, set up in the database of the app and brought
  /// up to date, ready to read and write.
  ///
  /// The database is set up first with `Database.initialize`; before, it
  /// throws a `NotInitializedError`.
  ///
  /// ```dart
  /// final dao = await PreferencesDao.initialize();
  /// ```
  static Future<PreferencesDao> initialize() async => PreferencesDao._(await PreferencesTables.initialize());

  /// Whether [dispose] was called: every read and write throws after it.
  bool get isDisposed => _tables.isDisposed;

  /// Every row of the table, in the order of their keys: `all.get()` reads
  /// them, `all.stream()` follows them, `all.delete()` empties the table.
  ///
  /// A write that leaves the rows as they were, such as a value written
  /// again, gives nothing to `all.stream()`, which ends on [dispose].
  ListSelection<StoredPreference> get all => ListSelection.of(_tables.values.order(column: (row) => row.key));

  /// The row kept under [key]: `key(k).get()` is `null` when there is none,
  /// and `key(k).delete()` does nothing then.
  KeySelection<StoredPreference> key(String key) => KeySelection.of(_tables.values.key(key));

  /// Keeps [preference] in place of the row under its key, or as a new row
  /// when there is none.
  ///
  /// Throws a `DatabaseWriteRejectedError` when the table refuses it.
  void save(StoredPreference preference) => _tables.values.save(preference).orThrow();

  /// Releases the lease of the database this DAO holds and leaves the
  /// database open: only `Database.dispose()` closes it. Calling it twice
  /// does nothing.
  Future<void> dispose() => _tables.dispose();
}
