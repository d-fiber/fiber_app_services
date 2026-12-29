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

import 'package:fiber_backend_services/src/cache/cache_store.dart';
import 'package:fiber_backend_services/src/types/values/clock.dart';

/// A [CacheStore] in memory, whose lifetimes follow [Clock], for tests.
///
/// A test of the cache or of a lock needs neither Valkey nor real waiting:
/// with a `FixedClock`, an entry expires the moment the clock is advanced
/// past its lifetime.
///
/// ```dart
/// setUp(() => CacheStore.use(MemoryCacheStore()));
/// ```
final class MemoryCacheStore implements CacheStore {
  /// The value and the expiration of each key, expired entries included
  /// until they are read.
  final Map<String, _Entry> _entries = {};

  /// How many keys hold a live value.
  int get length => _entries.keys.where((key) => _live(key) != null).length;

  Future<String?> _read(String key) async => _live(key);

  Future<List<String?>> _readKeys(List<String> keys) async => keys.map(_live).toList();

  Future<void> _write({required String key, required String value, required Duration ttl}) async =>
      _entries[key] = _Entry(value: value, until: Clock.now().add(ttl));

  Future<void> _writeEntries(List<CacheWrite> entries) async {
    for (final entry in entries) {
      await _write(key: entry.key, value: entry.value, ttl: entry.ttl);
    }
  }

  Future<void> _remove(List<String> keys) async => keys.forEach(_entries.remove);

  @override
  Future<bool> claim({required String key, required String token, required Duration hold}) async {
    if (_live(key) != null) return false;
    await _write(key: key, value: token, ttl: hold);
    return true;
  }

  @override
  Future<bool> release({required String key, required String token}) async {
    if (_live(key) != token) return false;
    _entries.remove(key);
    return true;
  }

  @override
  Future<bool> extend({required String key, required String token, required Duration hold}) async {
    if (_live(key) != token) return false;
    await _write(key: key, value: token, ttl: hold);
    return true;
  }

  @override
  Future<bool> releaseAfter({required CacheWrite write, required String key, required String token}) async {
    if (_live(key) != token) return false;
    _entries[write.key] = _Entry(value: write.value, until: Clock.now().add(write.ttl));
    _entries.remove(key);
    return true;
  }

  /// The value of [key] while it lives, or null once [Clock.now] reaches its
  /// expiration, which removes it.
  String? _live(String key) {
    final entry = _entries[key];
    if (entry == null) return null;
    if (!entry.until.isAfter(Clock.now())) {
      _entries.remove(key);
      return null;
    }
    return entry.value;
  }

  @override
  CacheEntry key(String key) => CacheEntry(
    get: () => _read(key),
    save: (value, ttl) => _write(key: key, value: value, ttl: ttl),
  );

  @override
  CacheEntries keys(List<String> keys) => CacheEntries(
    get: () => _readKeys(keys),
    delete: () => _remove(keys),
  );

  @override
  CacheWrites get all => CacheWrites(_writeEntries);
}

/// The value of a key of a [MemoryCacheStore], and when it expires.
final class _Entry {
  /// The text held.
  final String value;

  /// When the entry stops being read.
  final DateTime until;

  /// The [value], live until [until].
  const _Entry({required this.value, required this.until});
}
