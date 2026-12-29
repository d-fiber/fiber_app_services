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
import 'package:fiber_backend_services/src/clients/valkey/connection/valkey_client.dart';
import 'package:fiber_backend_services/src/engine/services.dart' show ValkeyStoreLocks, isValkeyStorePrefix;
import 'package:fiber_backend_services/src/support/whole_seconds.dart';

/// The [CacheStore] of the server, on Valkey.
///
/// Every key this store reads or writes starts with [prefix], so that two
/// projects, or two environments of one, share a Valkey database without
/// sharing a cache entry, a lock or a mark: the cache, the cron and the
/// mail all go through the store of `CacheCapability.initialize`, and a key of
/// one project is never a key of another.
///
/// Lifetimes are whole seconds, rounded up, because `SET ... EX` takes
/// seconds and a lifetime of a second and a half would otherwise fail every
/// write. Deletion uses `UNLINK`, which frees memory on a background thread
/// instead of holding Valkey's single thread for a large batch. A lock is
/// released by a script that checks the token and deletes in one step, so a
/// holder whose lease ran out cannot free a lock someone else now holds,
/// and extended by a script of the same shape, so it cannot extend one.
/// [releaseAfter] writes a computed value and releases its lock in one
/// script, which touches two keys: a Valkey cluster runs it only when both
/// share a slot, as the entry and the lock of a cache do through their hash
/// tag. Every other command touches one key, so that a batch spread over
/// several slots is never refused.
///
/// ```dart
/// CacheStore.use(ValkeyCacheStore(client: Valkey.client, prefix: 'staging-'));
/// ```
final class ValkeyCacheStore implements CacheStore {
  /// The Valkey client every command of this store goes through.
  final ValkeyClient _client;

  /// What every key of this store starts with in Valkey, empty for none.
  final String prefix;

  /// The locks of this store, whose commands and scripts the engine sends.
  final ValkeyStoreLocks _locks;

  /// A store on `client`, whose keys all start with [prefix].
  ///
  /// Throws an [ArgumentError] for a [prefix] longer than 16 characters or
  /// with anything but lowercase letters, digits or dashes.
  ValkeyCacheStore({required this._client, this.prefix = ''})
    : _locks = ValkeyStoreLocks(client: _client, prefix: prefix) {
    if (!isValkeyStorePrefix(prefix)) {
      throw ArgumentError.value(
        prefix,
        'prefix',
        'is not at most 16 lowercase letters, digits or dashes',
      );
    }
  }

  /// The key [key] names in Valkey, with [prefix] in front.
  String _named(String key) => '$prefix$key';

  Future<String?> _read(String key) async => await _client.command(['GET', _named(key)]) as String?;

  /// Sends one `GET` per key, pipelined, rather than one `MGET`: the keys
  /// of a batch sit in different slots of a Valkey cluster, which refuses an
  /// `MGET` across slots, while a command of one key goes to the node that
  /// holds it. On a single server the batch still costs one round trip.
  Future<List<String?>> _lookUp(List<String> keys) async {
    if (keys.isEmpty) return const [];
    final replies = await _client.pipeline(keys.map((key) => ['GET', _named(key)]).toList());
    return replies.cast<String?>();
  }

  Future<void> _write({required String key, required String value, required Duration ttl}) =>
      _client.command(['SET', _named(key), value, 'EX', ttl.wholeSeconds]);

  Future<void> _writeEntries(List<CacheWrite> entries) => _client.pipeline(
    entries.map((entry) => ['SET', _named(entry.key), entry.value, 'EX', entry.ttl.wholeSeconds]).toList(),
  );

  /// Runs one script, so that nothing removes the lock between its check
  /// and the write, and a miss costs three round trips rather than four.
  @override
  Future<bool> releaseAfter({required CacheWrite write, required String key, required String token}) =>
      _locks.releaseAfter(key: key, token: token, entry: write.key, value: write.value, ttl: write.ttl);

  /// Sends one `UNLINK` per key, pipelined and in the order of [keys], for
  /// the reason [_lookUp] gives: the cache removes the lock of a key right
  /// before its entry, and the order of a pipeline holds on the node that
  /// has both.
  Future<void> _remove(List<String> keys) async {
    if (keys.isEmpty) return;
    await _client.pipeline(keys.map((key) => ['UNLINK', _named(key)]).toList());
  }

  @override
  Future<bool> claim({required String key, required String token, required Duration hold}) =>
      _locks.claim(key: key, token: token, hold: hold);

  /// Takes the lock at [key] for [hold] under [token] when it is free, and
  /// answers true as well when [token] already holds it, without changing
  /// its expiry.
  ///
  /// A unique gate of the queues claims its key under the identifier of the
  /// job, so that the same job let through once, then sent again because
  /// the relay turn that sent it rolled back, is not dropped as a duplicate
  /// of itself, while any other job still is. One script takes the lock and
  /// reads it, so that a lock expiring between the two never drops the job.
  ///
  /// ```dart
  /// await store.claimOrKeep('q:unique:reminders:42', jobId, hold); // true
  /// await store.claimOrKeep('q:unique:reminders:42', jobId, hold); // true
  /// await store.claimOrKeep('q:unique:reminders:42', otherId, hold); // false
  /// ```
  Future<bool> claimOrKeep({required String key, required String token, required Duration hold}) =>
      _locks.claimOrKeep(key, token, hold: hold);

  @override
  Future<bool> release({required String key, required String token}) => _locks.release(key: key, token: token);

  @override
  Future<bool> extend({required String key, required String token, required Duration hold}) =>
      _locks.extend(key: key, token: token, hold: hold);

  @override
  CacheEntry key(String key) => CacheEntry(
    get: () => _read(key),
    save: (value, ttl) => _write(key: key, value: value, ttl: ttl),
  );

  @override
  CacheEntries keys(List<String> keys) => CacheEntries(
    get: () => _lookUp(keys),
    delete: () => _remove(keys),
  );

  @override
  CacheWrites get all => CacheWrites(_writeEntries);
}
