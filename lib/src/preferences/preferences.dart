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

import 'package:fiber_app_services/src/preferences/encryption/value_vault.dart';
import 'package:fiber_app_services/src/preferences/storage/database_preferences_storage.dart';
import 'package:fiber_app_services/src/preferences/storage/preferences_storage.dart';
import 'package:fiber_app_services/src/preferences/store/preferences_store.dart';
import 'package:fiber_database/fiber_database.dart';
import 'package:flutter/foundation.dart';

/// Loads and releases the preferences of the app.
///
/// An app built with `fiber_app_services` leaves it to
/// `FiberServices.initialize()` and `FiberServices.dispose()`, and calls it
/// only in a test that uses the preferences alone, most often with a
/// storage in memory:
///
/// ```dart
/// setUp(() => Preferences.initialize(storage: MemoryPreferencesStorage()));
/// tearDown(Preferences.dispose);
/// ```
// The app has one set of preferences, read from anywhere, so its members
// are static.
final class Preferences {
  const Preferences._();

  /// Loads every preference from the database of the app, so that a
  /// preference is then read without waiting.
  ///
  /// Calling it again gives the same future; after a failure, a later call
  /// tries again. It throws the `DatabaseSetupError`s of the database as
  /// they are. An encrypted value that could not be read is listed in
  /// `Preferences.store.issues` rather than thrown.
  ///
  /// The database is set up with `Database.initialize(keys: keys)` when the
  /// app did not do it first. A test on a database in memory sets it up
  /// before:
  ///
  /// ```dart
  /// await Database.initialize(isInMemory: true);
  /// await Preferences.initialize(keys: MemoryKeyStore());
  /// ```
  ///
  /// The parameters are for tests: [storage] replaces the database, most
  /// often with a `MemoryPreferencesStorage`; [keys] replaces the key store
  /// of the system, a test of an encrypted preference giving a
  /// `MemoryKeyStore`; [isEncryptingValues] set to `false` keeps encrypted
  /// values in plain text, as on the web.
  static Future<void> initialize({
    PreferencesStorage? storage,
    DatabaseKeyStore keys = const DatabaseKeyStore.secure(),
    @visibleForTesting bool isEncryptingValues = !kIsWeb,
  }) => PreferencesStore.load(
    storage: () async => storage ?? await _databaseStorage(keys),
    vault: ValueVault(keys: isEncryptingValues ? keys.named(ValueVault.keyName) : null),
  );

  /// Every preference of the app at once, loaded by [initialize]: the keys
  /// kept, the reset of one preference, or the reset of all of them.
  ///
  /// ```dart
  /// await Preferences.store.all.delete();
  /// ```
  ///
  /// Throws a `NotInitializedError` before [initialize]
  /// completes and after [dispose].
  static PreferencesStore get store => PreferencesStore.current;

  /// Whether the preferences can be read: `true` once [initialize]
  /// completed, `false` again from [dispose], and `false` all along when
  /// the loading fails.
  ///
  /// A screen shown before the end of the startup follows it rather than
  /// reading a preference too early:
  ///
  /// ```dart
  /// Preferences.isInitialized.value;               // false
  /// await Preferences.initialize();
  /// Preferences.isInitialized.value;               // true
  /// Preferences.isInitialized.stream.listen(show); // true, then false
  /// await Preferences.dispose();
  /// ```
  static Observable<bool> get isInitialized => PreferencesStore.isLoaded;

  /// Releases the preferences and their access to the database.
  ///
  /// The streams of the preferences end, and a preference read after it
  /// throws a `NotInitializedError` until [initialize] runs
  /// again. The database stays open until `Database.dispose()`.
  static Future<void> dispose() => PreferencesStore.unload();

  /// The storage in the database of the app, set up first.
  static Future<PreferencesStorage> _databaseStorage(DatabaseKeyStore keys) async {
    await Database.initialize(keys: keys);
    return DatabasePreferencesStorage.initialize();
  }
}
