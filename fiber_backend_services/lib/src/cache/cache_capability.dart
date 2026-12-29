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
import 'package:fiber_backend_services/src/cache/drivers/valkey_cache_store.dart';
import 'package:fiber_backend_services/src/clients/valkey/valkey.dart';
import 'package:fiber_backend_services/src/environment/policy.dart';
import 'package:fiber_observable/fiber_observable.dart';

/// The cache of the server: the store every `CacheClient` reads and
/// writes, and the settings they share.
///
/// A declared cache holds only its namespace and its lifetime, and reads
/// the store at each call, so that a test can swap the store without
/// touching the declarations. This class makes Valkey that store when the
/// server starts, and holds what every cache shares: the lifetime of an
/// entry when the cache does not say, and how long a computation holds the
/// lock of its key.
///
/// A project calls none of it: `Services.initialize()` calls [initialize] right
/// after `Valkey.initialize`, and a test that runs without Valkey gives a
/// `MemoryCacheStore` to [CacheStore.use].
///
/// ```dart
/// await Valkey.initialize(environment.get<String>('VALKEY_URL'));
/// CacheCapability.initialize();
/// ```
abstract final class CacheCapability {
  /// Whether [initialize] completed and [dispose] has not run since.
  static final ObservableBoolean _isInitialized = ObservableBoolean();

  /// Whether the cache store of Valkey is in place, now and as it changes:
  /// `false` before [initialize] and after [dispose].
  static Observable<bool> get isInitialized => _isInitialized.observable();

  /// Makes a [ValkeyCacheStore] on `Valkey.client`, whose keys all start
  /// with [prefix], the store of every cache, every shared lock and every
  /// mark of the mail.
  ///
  /// Two projects on one Valkey database each give their own [prefix], so
  /// that neither reads, clears nor locks a key of the other; the queues
  /// take theirs from `QUEUE_URL`, in the same shape. `Services.initialize()`
  /// calls it right after `Valkey.initialize`, as it calls `RateLimiter.initialize`.
  /// Valkey does not do it itself, so that the client knows nothing of the
  /// cache built on it. A test that wants the real store initializes Valkey, then
  /// calls it; one that does not gives a `MemoryCacheStore` to
  /// [CacheStore.use] instead.
  ///
  /// Throws an [ArgumentError] for a [prefix] that is not at most 16
  /// lowercase letters, digits or dashes, and a [NotInitializedError] before
  /// `Valkey.initialize`.
  ///
  /// ```dart
  /// CacheCapability.initialize(prefix: 'staging-');
  /// ```
  static void initialize({String prefix = ''}) {
    CacheStore.use(ValkeyCacheStore(client: Valkey.client, prefix: prefix));
    _isInitialized.set(true);
  }

  /// Takes the store of Valkey away, so that a cache read throws until
  /// [initialize] or [CacheStore.use] gives one again; does nothing before
  /// [initialize].
  static void dispose() {
    if (_isInitialized.isFalse) return;
    CacheStore.use(null);
    _isInitialized.set(false);
  }

  /// The lifetime of an entry when the cache does not say: long, since a
  /// cache is correct at any lifetime and only its freshness changes.
  static Duration get defaultTtl => Policy.duration('cache.default_ttl_ms');

  /// How long a computation holds the fleet-wide lock of its key, which is
  /// also the longest another instance waits for its value.
  static Duration get lockHold => Policy.duration('cache.lock_hold_ms');
}
