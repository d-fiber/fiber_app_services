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
import 'package:fiber_backend_services/src/types/values/identifier.dart';
import 'package:test/test.dart';

/// Checks that a [CacheStore] keeps the promises the cache is written
/// against, so that the in-memory store and Valkey are interchangeable.
///
/// The cache and the shared lock are written against the port alone, so a
/// store that rounds a lifetime down, or lets someone else release a lock,
/// breaks them only where that store runs. Running the same tests on every
/// store keeps the test doubles honest too.
///
/// The tests cover reads alone and in a batch, lifetimes, deletion, claims
/// that only their holder releases or extends, and a write that only the
/// holder of a lock makes.
/// [create] gives a fresh, empty store. [elapse] lets a lifetime pass:
/// moving a fake clock for the in-memory store, waiting for Valkey, whose
/// lifetimes run on its own clock.
///
/// The test file of each store calls it inside a group.
///
/// ```dart
/// group('MemoryCacheStore', () {
///   cacheStoreConformity(
///     create: MemoryCacheStore.new,
///     elapse: (duration) async => clock.advance(duration),
///   );
/// });
/// ```
void cacheStoreConformity({
  required CacheStore Function() create,
  required Future<void> Function(Duration duration) elapse,
}) {
  late CacheStore store;
  final prefix = 'conformity-${Identifier.next()}';
  String key(String name) => '$prefix/$name';

  setUp(() => store = create());

  test('a value written comes back, alone and in a batch, in order', () async {
    await store.key(key('a')).save('one', ttl: const Duration(minutes: 1));
    await store.all.save([
      CacheWrite(key: key('b'), value: 'two', ttl: const Duration(minutes: 1)),
      CacheWrite(key: key('c'), value: 'three', ttl: const Duration(minutes: 1)),
    ]);
    expect(await store.key(key('a')).get(), 'one');
    expect(await store.keys([key('c'), key('missing'), key('b')]).get(), [
      'three',
      null,
      'two',
    ]);
  });

  test('a key never written answers null', () async {
    expect(await store.key(key('never')).get(), isNull);
    expect(await store.keys(const []).get(), isEmpty);
  });

  test('an entry past its lifetime is gone', () async {
    await store.key(key('short')).save('v', ttl: const Duration(seconds: 1));
    await elapse(const Duration(milliseconds: 1500));
    expect(await store.key(key('short')).get(), isNull);
  });

  test('a deleted key is gone, and deleting a missing one succeeds', () async {
    await store.key(key('d')).save('v', ttl: const Duration(minutes: 1));
    await store.keys([key('d'), key('never')]).delete();
    expect(await store.key(key('d')).get(), isNull);
  });

  test('a claim succeeds once, and only its holder releases it', () async {
    expect(
      await store.claim(key: key('lock'), token: 'first', hold: const Duration(minutes: 1)),
      isTrue,
    );
    expect(
      await store.claim(key: key('lock'), token: 'second', hold: const Duration(minutes: 1)),
      isFalse,
    );
    expect(await store.release(key: key('lock'), token: 'second'), isFalse);
    expect(await store.release(key: key('lock'), token: 'first'), isTrue);
    expect(
      await store.claim(key: key('lock'), token: 'second', hold: const Duration(minutes: 1)),
      isTrue,
    );
  });

  test('only the holder of a claim extends it, and it then lives on', () async {
    const hold = Duration(seconds: 2);
    expect(await store.claim(key: key('lease'), token: 'holder', hold: hold), isTrue);
    expect(await store.extend(key: key('lease'), token: 'other', hold: hold), isFalse);
    await elapse(const Duration(milliseconds: 1500));
    expect(await store.extend(key: key('lease'), token: 'holder', hold: hold), isTrue);
    await elapse(const Duration(milliseconds: 1500));
    expect(
      await store.claim(key: key('lease'), token: 'other', hold: hold),
      isFalse,
      reason: 'the extended claim outlives its first two seconds',
    );
    await elapse(const Duration(milliseconds: 1000));
    expect(await store.extend(key: key('lease'), token: 'holder', hold: hold), isFalse);
    expect(await store.claim(key: key('lease'), token: 'other', hold: hold), isTrue);
  });

  test('a holder writes and frees its lock in one step', () async {
    const hold = Duration(minutes: 1);
    expect(await store.claim(key: key('fill-lock'), token: 'holder', hold: hold), isTrue);
    expect(
      await store.releaseAfter(
        write: CacheWrite(key: key('fill'), value: 'computed', ttl: hold),
        key: key('fill-lock'),
        token: 'holder',
      ),
      isTrue,
    );
    expect(await store.key(key('fill')).get(), 'computed');
    expect(await store.claim(key: key('fill-lock'), token: 'next', hold: hold), isTrue);
  });

  test('a lock lost or removed writes nothing', () async {
    const hold = Duration(minutes: 1);
    expect(await store.claim(key: key('lost-lock'), token: 'other', hold: hold), isTrue);
    expect(
      await store.releaseAfter(
        write: CacheWrite(key: key('lost'), value: 'stale', ttl: hold),
        key: key('lost-lock'),
        token: 'holder',
      ),
      isFalse,
    );
    expect(
      await store.releaseAfter(
        write: CacheWrite(key: key('lost'), value: 'stale', ttl: hold),
        key: key('never-locked'),
        token: 'holder',
      ),
      isFalse,
    );
    expect(await store.key(key('lost')).get(), isNull);
    expect(await store.release(key: key('lost-lock'), token: 'other'), isTrue);
  });
}
