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

import 'package:fiber_backend_services/capabilities.dart';
import 'package:fiber_backend_services/testing.dart';

/// What a store that fails throws unless told otherwise, the [Exception] of a
/// Valkey that does not answer.
const Object storeDown = FormatException('store down');

/// What the Valkey client throws once it is closed, an [Error] rather than an
/// [Exception].
final Object clientClosed = StateError('The Valkey client is closed.');

/// A cache store that fails every lock and every read with [failure], as
/// Valkey does when it is down.
final class BrokenStore implements CacheStore {
  /// What every call throws.
  final Object failure;

  /// A store that throws [failure], [storeDown] by default.
  BrokenStore([this.failure = storeDown]);

  Future<String?> _read(String key) async => _fail(failure);

  @override
  Future<bool> claim({required String key, required String token, required Duration hold}) async => _fail(failure);

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  CacheEntry key(String key) => CacheEntry(
    get: () => _read(key),
    save: (_, _) => throw UnimplementedError('save'),
  );
}

/// A cache store whose locks work and whose reads fail with [failure], so
/// that the occurrence lock is taken and the pause that follows is the call
/// that fails.
final class PauselessStore implements CacheStore {
  /// What every read throws.
  final Object failure;

  /// The store in memory that holds the locks.
  final MemoryCacheStore _locks = MemoryCacheStore();

  /// A store whose reads throw [failure], [storeDown] by default.
  PauselessStore([this.failure = storeDown]);

  Future<String?> _read(String key) async => _fail(failure);

  @override
  Future<bool> claim({required String key, required String token, required Duration hold}) =>
      _locks.claim(key: key, token: token, hold: hold);

  @override
  Future<bool> release({required String key, required String token}) => _locks.release(key: key, token: token);

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  CacheEntry key(String key) => CacheEntry(
    get: () => _read(key),
    save: (_, _) => throw UnimplementedError('save'),
  );
}

/// A cache store whose reads answer and whose locks fail with [failure], so
/// that the lock is the call that fails.
final class LocklessStore implements CacheStore {
  /// What every lock throws.
  final Object failure;

  /// The store in memory that answers the reads.
  final MemoryCacheStore _memory = MemoryCacheStore();

  /// A store whose locks throw [failure], [storeDown] by default.
  LocklessStore([this.failure = storeDown]);

  Future<String?> _read(String key) => _memory.key(key).get();

  @override
  Future<bool> claim({required String key, required String token, required Duration hold}) async => _fail(failure);

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  CacheEntry key(String key) => CacheEntry(
    get: () => _read(key),
    save: (_, _) => throw UnimplementedError('save'),
  );
}

/// A cache store whose locks work and whose writes fail with [failure], so
/// that a cron runs without its state being written.
final class StatelessStore implements CacheStore {
  /// What every write throws.
  final Object failure;

  /// The store in memory that holds the locks.
  final MemoryCacheStore _locks = MemoryCacheStore();

  /// A store whose writes throw [failure], [storeDown] by default.
  StatelessStore([this.failure = storeDown]);

  Future<String?> _read(String key) => _locks.key(key).get();

  @override
  Future<bool> claim({required String key, required String token, required Duration hold}) =>
      _locks.claim(key: key, token: token, hold: hold);

  @override
  Future<bool> release({required String key, required String token}) => _locks.release(key: key, token: token);

  Future<void> _write({required String key, required String value, required Duration ttl}) async => _fail(failure);

  Future<void> _writeEntries(List<CacheWrite> entries) async => _fail(failure);

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  CacheEntry key(String key) => CacheEntry(
    get: () => _read(key),
    save: (value, ttl) => _write(key: key, value: value, ttl: ttl),
  );

  @override
  CacheWrites get all => CacheWrites(_writeEntries);
}

/// A cache store whose locks are taken and never given back, the release
/// throwing [failure], as a Valkey client closed mid-run does.
final class UnreleasableStore implements CacheStore {
  /// What every release throws.
  final Object failure;

  /// The store in memory that holds the locks and the states.
  final MemoryCacheStore _memory = MemoryCacheStore();

  /// A store whose releases throw [failure].
  UnreleasableStore(this.failure);

  Future<String?> _read(String key) => _memory.key(key).get();

  @override
  Future<bool> claim({required String key, required String token, required Duration hold}) =>
      _memory.claim(key: key, token: token, hold: hold);

  @override
  Future<bool> release({required String key, required String token}) async => _fail(failure);

  Future<void> _write({required String key, required String value, required Duration ttl}) =>
      _memory.key(key).save(value, ttl: ttl);

  Future<void> _writeEntries(List<CacheWrite> entries) => _memory.all.save(entries);

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  CacheEntry key(String key) => CacheEntry(
    get: () => _read(key),
    save: (value, ttl) => _write(key: key, value: value, ttl: ttl),
  );

  @override
  CacheWrites get all => CacheWrites(_writeEntries);
}

/// Throws [failure], an [Exception] or an [Error] chosen by the test, with
/// the trace of the call.
Never _fail(Object failure) => Error.throwWithStackTrace(failure, StackTrace.current);
