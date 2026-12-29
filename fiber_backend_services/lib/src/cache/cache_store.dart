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

import 'package:fiber_observable/fiber_observable.dart';
import 'package:meta/meta.dart';

/// One entry [CacheWrites.save] writes: its key, its text and how long
/// it lives.
///
/// Two writes of the same key, text and life are equal, so that a test
/// compares what a store was asked to write.
///
/// ```dart
/// const write = CacheWrite(key: 'sessions/42', value: '{"v":1}', ttl: Duration(minutes: 5));
/// ```
@immutable
final class CacheWrite {
  /// The key written.
  final String key;

  /// The text written.
  final String value;

  /// How long the entry lives.
  final Duration ttl;

  /// The write of [value] at [key], living [ttl].
  const CacheWrite({required this.key, required this.value, required this.ttl});

  @override
  bool operator ==(Object other) => other is CacheWrite && other.key == key && other.value == value && other.ttl == ttl;

  @override
  int get hashCode => Object.hash(key, value, ttl);

  @override
  String toString() => 'CacheWrite($key, $value, $ttl)';
}

/// Where cache entries and locks live: the port the cache is written
/// against.
///
/// Valkey fills it in production; a test fills it with the in-memory store
/// of `package:fiber_backend_services/testing.dart`. Both pass the same conformity suite,
/// which is what makes them interchangeable.
abstract interface class CacheStore {
  /// The store of every cache, null until [use] gives one.
  static CacheStore? _current;

  /// The store the cache uses, the one given to [use]: Valkey once
  /// `CacheCapability.initialize` ran, or a test's in-memory store.
  ///
  /// Throws a [NotInitializedError] before either, which says that the
  /// server initializes the cache and that a test gives its own store.
  static CacheStore get current =>
      _current ??
      (throw NotInitializedError(
        name: 'CacheStore',
        remedy: 'await CacheCapability.initialize() first, or in a test call CacheStore.use with a MemoryCacheStore',
      ));

  /// Makes [store] the store of every cache, and answers the previous one.
  ///
  /// Answering the previous store lets a test put it back when it ends.
  ///
  /// ```dart
  /// final previous = CacheStore.use(MemoryCacheStore());
  /// addTearDown(() => CacheStore.use(previous));
  /// ```
  static CacheStore? use(CacheStore? store) {
    final previous = _current;
    _current = store;
    return previous;
  }

  /// The entry under [key], which [CacheEntry.get] reads and
  /// [CacheEntry.save] writes.
  CacheEntry key(String key);

  /// The entries under [keys], which [CacheEntries.get] reads and
  /// [CacheEntries.delete] removes, each in one round trip.
  CacheEntries keys(List<String> keys);

  /// Every entry of the store, which [CacheWrites.save] writes several at
  /// once.
  CacheWrites get all;

  /// Writes [token] under [key] only if nothing is there, for [hold], and
  /// answers whether it did.
  Future<bool> claim({required String key, required String token, required Duration hold});

  /// Removes [key] only if it still holds [token], and answers whether it
  /// did.
  Future<bool> release({required String key, required String token});

  /// Holds [key] for [hold] from now, only if it still holds [token], and
  /// answers whether it did.
  Future<bool> extend({required String key, required String token, required Duration hold});

  /// Writes [write] and removes the lock [key], in one atomic step, only
  /// if [key] still holds [token], and answers whether it did.
  ///
  /// A holder that computed a value under its lock publishes it this way. A
  /// lock that someone removed or took since means the value may be stale,
  /// computed from a source that changed while it ran: the cache removes
  /// the lock of a key together with its entry, so a holder whose lock is
  /// gone writes nothing, and the removal wins. Checked apart from the
  /// write, the lock could be removed between the check and the write,
  /// which is why both are one step.
  ///
  /// ```dart
  /// final kept = await store.releaseAfter(
  ///   ('sessions/42', text, const Duration(minutes: 5)),
  ///   'lock:sessions/42',
  ///   token,
  /// );
  /// ```
  Future<bool> releaseAfter({required CacheWrite write, required String key, required String token});
}

/// The entry of a [CacheStore] under one key, as [CacheStore.key] selects
/// it.
///
/// A store builds it from what reads and writes the key:
///
/// ```dart
/// @override
/// CacheEntry key(String key) => CacheEntry(
///   get: () => _read(key),
///   save: (value, ttl) => _write(key, value, ttl),
/// );
/// ```
final class CacheEntry {
  /// What [get] runs.
  final Future<String?> Function() _get;

  /// What [save] runs.
  final Future<void> Function(String value, Duration ttl) _save;

  /// The entry `get` reads and `save` writes.
  CacheEntry({required this._get, required this._save});

  /// The value of the entry, or `null` when there is none or it expired.
  Future<String?> get() => _get();

  /// Writes [value] in the entry, to expire after [ttl].
  Future<void> save(String value, {required Duration ttl}) => _save(value, ttl);
}

/// The entries of a [CacheStore] under several keys, as [CacheStore.keys]
/// selects them.
final class CacheEntries {
  /// What [get] runs.
  final Future<List<String?>> Function() _get;

  /// What [delete] runs.
  final Future<void> Function() _delete;

  /// The entries `get` reads and `delete` removes.
  CacheEntries({required this._get, required this._delete});

  /// The values of the entries, in the order of their keys, in one round
  /// trip; `null` for one that is not there or expired.
  Future<List<String?>> get() => _get();

  /// Removes the entries; a key that does not exist is not an error.
  Future<void> delete() => _delete();
}

/// Every entry of a [CacheStore], as [CacheStore.all] selects them.
final class CacheWrites {
  /// What [save] runs.
  final Future<void> Function(List<CacheWrite> entries) _save;

  /// The entries `save` writes.
  CacheWrites(this._save);

  /// Writes every entry of [entries], each with its own lifetime, in one
  /// round trip.
  Future<void> save(List<CacheWrite> entries) => _save(entries);
}
