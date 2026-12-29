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

import 'dart:async';
import 'dart:io';

import 'package:fiber_backend_services/fiber_backend_services.dart';
import 'package:fiber_backend_services/src/clients/valkey/connection/valkey_url.dart';
import 'package:fiber_backend_services/testing.dart';
import 'package:meta/meta.dart';

import '../support/clients.dart';

final class _BrokenStore implements CacheStore {
  Never _fail() => throw const ValkeyUnavailable('down');

  Future<String?> _read(String key) async => _fail();

  Future<List<String?>> _readKeys(List<String> keys) async => _fail();

  Future<void> _write({required String key, required String value, required Duration ttl}) async => _fail();

  Future<void> _writeEntries(List<CacheWrite> entries) async => _fail();

  Future<void> _remove(List<String> keys) async => _fail();

  @override
  Future<bool> claim({required String key, required String token, required Duration hold}) async => _fail();

  @override
  Future<bool> release({required String key, required String token}) async => _fail();

  @override
  Future<bool> extend({required String key, required String token, required Duration hold}) async => _fail();

  @override
  Future<bool> releaseAfter({
    required CacheWrite write,
    required String key,
    required String token,
  }) async => _fail();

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

final class _ExtensionCounter implements CacheStore {
  final MemoryCacheStore inner;
  int extensions = 0;

  _ExtensionCounter(this.inner);

  @override
  Future<bool> extend({required String key, required String token, required Duration hold}) {
    extensions++;
    return inner.extend(key: key, token: token, hold: hold);
  }

  Future<String?> _read(String key) => inner.key(key).get();

  Future<List<String?>> _readKeys(List<String> keys) => inner.keys(keys).get();

  Future<void> _write({required String key, required String value, required Duration ttl}) =>
      inner.key(key).save(value, ttl: ttl);

  Future<void> _writeEntries(List<CacheWrite> entries) => inner.all.save(entries);

  Future<void> _remove(List<String> keys) => inner.keys(keys).delete();

  @override
  Future<bool> claim({required String key, required String token, required Duration hold}) =>
      inner.claim(key: key, token: token, hold: hold);

  @override
  Future<bool> release({required String key, required String token}) => inner.release(key: key, token: token);

  @override
  Future<bool> releaseAfter({
    required CacheWrite write,
    required String key,
    required String token,
  }) => inner.releaseAfter(write: write, key: key, token: token);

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

const double _betaThatMissesOnceInAMillionRuns = 1000000000;

Future<void> _storeEnvelopeUnderK({required CacheStore store, required String envelope}) async {
  await store.key('g:test:counter').save('generation-1', ttl: const Duration(days: 1));
  await store.key('c:{test:counter/k}').save(envelope, ttl: const Duration(days: 1));
}

@immutable
final class _Count extends JsonModel {
  final int n;

  const _Count(this.n);

  factory _Count.fromJson(Map<String, Object?> json) => _Count(json['n']! as int);

  @override
  Map<String, Object?> toJson() => {'n': n};

  @override
  bool operator ==(Object other) => other is _Count && other.n == n;

  @override
  int get hashCode => n.hashCode;

  @override
  String toString() => '_Count($n)';
}

/// What [read] answers once it answers [expected], or after two seconds of
/// asking, since a value the engine writes lands a few turns of the event
/// loop after its computation answered.
Future<Object?> _eventually({required Future<Object?> Function() read, required Object expected}) async {
  final deadline = DateTime.now().add(const Duration(seconds: 2));
  var value = await read();
  while (value != expected && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    value = await read();
  }
  return value;
}

CacheClientBuilder<_Count> _counter({
  Duration ttl = const Duration(minutes: 1),
  double beta = 0,
}) => CacheClientBuilder<_Count>('test:counter')
  ..lifetime(ttl)
  ..earlyRefresh(beta);

void main() {
  late FixedClock clock;
  late MemoryCacheStore store;
  late LogRecorder log;

  setUp(() {
    Models.register<_Count>(_Count.fromJson);
    clock = FixedClock(DateTime.utc(2026, 10));
    Clock.use(clock.now);
    store = MemoryCacheStore();
    CacheStore.use(store);
    log = LogRecorder();
    Logger.configure(sink: log.call);
  });

  tearDown(() {
    CacheStore.use(null);
    Clock.reset();
    Logger.reset();
  });

  group(
    'CacheStore',
    () => test('says the cache store is filled by the server, or by a test', () {
      CacheStore.use(null);
      expect(
        () => CacheStore.current,
        throwsA(
          isA<NotInitializedError>().having(
            (e) => e.message,
            'message',
            'CacheStore is not initialized: await CacheCapability.initialize() first, '
                'or in a test call CacheStore.use with a MemoryCacheStore.',
          ),
        ),
      );
    }),
  );

  group('CacheCapability.initialize', () {
    test(
      'refuses to initialize before Valkey is initialized',
      () => expect(CacheCapability.initialize, throwsA(isA<NotInitializedError>())),
    );

    test('makes Valkey the store of every cache', () async {
      await Valkey.initialize(Platform.environment['VALKEY_TEST_URL'] ?? '');
      addTearDown(Valkey.dispose);
      CacheCapability.initialize();
      final id = Identifier.next();
      await _counter().key(id).save(const _Count(7));
      expect(
        await Valkey.client.command(['EXISTS', 'c:{test:counter/$id}']),
        1,
        reason: 'the entry lives in Valkey, not in a memory store',
      );
    });

    test('puts the prefix of the project before every key', () async {
      await Valkey.initialize(Platform.environment['VALKEY_TEST_URL'] ?? '');
      addTearDown(Valkey.dispose);
      CacheCapability.initialize(prefix: 'project-a-');
      final id = Identifier.next();
      await _counter().key(id).save(const _Count(7));
      expect(
        await Valkey.client.command([
          'EXISTS',
          'project-a-c:{test:counter/$id}',
          'project-a-g:test:counter',
        ]),
        2,
      );
      expect(
        await Valkey.client.command(['EXISTS', 'c:{test:counter/$id}']),
        0,
        reason: 'a project without the prefix does not see the entry',
      );
    });
  });

  group('CacheClient', () {
    test('a value set comes back, under the namespace and a slash', () async {
      final cache = _counter();
      await cache.key('a').save(const _Count(1));
      await cache.all.save({'b': const _Count(2), 'c': const _Count(3)});
      expect(await cache.key('a').get(), const _Count(1));
      expect(await cache.keys(['c', 'x', 'b']).get(), [
        const _Count(3),
        null,
        const _Count(2),
      ]);
      expect(await store.key('c:{test:counter/a}').get(), isNotNull);
    });

    test('an entry expires after its lifetime and its jitter', () async {
      final cache = _counter(ttl: const Duration(minutes: 10));
      await cache.key('a').save(const _Count(1));
      clock.advance(const Duration(minutes: 9));
      expect(await cache.key('a').get(), const _Count(1));
      clock.advance(const Duration(minutes: 2));
      expect(await cache.key('a').get(), isNull);
    });

    test('upsert computes once for ten callers at the same time', () async {
      final cache = _counter();
      var computations = 0;
      final gate = Completer<void>();
      Future<_Count> compute() async {
        computations++;
        await gate.future;
        return const _Count(42);
      }

      final callers = [for (var i = 0; i < 10; i++) cache.key('k').getOrSave(compute)];
      gate.complete();
      expect(await Future.wait(callers), List.filled(10, const _Count(42)));
      expect(computations, 1);
      expect(
        await cache.key('k').getOrSave(() async => const _Count(0)),
        const _Count(42),
      );
    });

    test(
      'upsert waits for the instance that holds the lock, even past 500 ms',
      () async {
        final cache = _counter();
        expect(
          await store.claim(
            key: 'l:{test:counter/k}',
            token: 'other',
            hold: CacheCapability.lockHold,
          ),
          isTrue,
        );
        var computations = 0;
        Timer(
          const Duration(milliseconds: 900),
          () => cache.key('k').save(const _Count(7)),
        );
        final value = await cache.key('k').getOrSave(() async {
          computations++;
          return const _Count(1);
        });
        expect(
          value,
          const _Count(7),
          reason: 'the value of the holder is read',
        );
        expect(computations, 0, reason: 'only the holder computes');
      },
    );

    test(
      'upsert computes once the lock is free and nothing was written',
      () async {
        final cache = _counter();
        expect(
          await store.claim(
            key: 'l:{test:counter/j}',
            token: 'other',
            hold: CacheCapability.lockHold,
          ),
          isTrue,
        );
        Timer(
          const Duration(milliseconds: 300),
          () => store.release(key: 'l:{test:counter/j}', token: 'other'),
        );
        final stopwatch = Stopwatch()..start();
        expect(
          await cache.key('j').getOrSave(() async => const _Count(3)),
          const _Count(3),
        );
        expect(
          stopwatch.elapsed,
          lessThan(const Duration(seconds: 2)),
          reason: 'a freed lock is claimed without waiting for its hold',
        );
      },
    );

    test('a fill that read the source before a delete does not write '
        'its value after it', () async {
      final cache = _counter();
      final reading = Completer<void>();
      final answer = Completer<void>();
      final fill = cache.key('k').getOrSave(() async {
        reading.complete();
        await answer.future;
        return const _Count(1);
      });
      await reading.future;
      await cache.key('k').delete();
      answer.complete();

      expect(await fill, const _Count(1), reason: 'its caller gets its value');
      expect(
        await cache.key('k').get(),
        isNull,
        reason: 'the value read before the delete would be stale',
      );
    });

    test('a fill that read the source before a set does not overwrite '
        'the value set', () async {
      final cache = _counter();
      final reading = Completer<void>();
      final answer = Completer<void>();
      final fill = cache.key('k').getOrSave(() async {
        reading.complete();
        await answer.future;
        return const _Count(1);
      });
      await reading.future;
      await cache.key('k').save(const _Count(2));
      answer.complete();
      await fill;

      expect(await cache.key('k').get(), const _Count(2));
    });

    test('an early refresh that read the source before a delete does not '
        'write its value after it', () async {
      final cache = _counter(
        ttl: const Duration(seconds: 10),
        beta: _betaThatMissesOnceInAMillionRuns,
      );
      await cache.key('k').getOrSave(() async {
        clock.advance(const Duration(milliseconds: 10));
        return const _Count(1);
      });
      clock.advance(const Duration(seconds: 9));
      final reading = Completer<void>();
      final answer = Completer<void>();
      final done = Completer<void>();
      await cache.key('k').getOrSave(() async {
        reading.complete();
        await answer.future;
        scheduleMicrotask(done.complete);
        return const _Count(2);
      });
      await reading.future;
      await cache.key('k').delete();
      answer.complete();
      await done.future;
      await Future<void>.delayed(Duration.zero);

      expect(await cache.key('k').get(), isNull);
    });

    test('a computation that outlives the hold of its lock still writes '
        'its value', () async {
      final cache = _counter();
      final value = await cache.key('k').getOrSave(() async {
        clock.advance(CacheCapability.lockHold * 0.8);
        await Future<void>.delayed(CacheCapability.lockHold * 0.6);
        clock.advance(CacheCapability.lockHold * 0.8);
        return const _Count(5);
      });

      expect(value, const _Count(5));
      expect(
        await cache.key('k').get(),
        const _Count(5),
        reason: 'the holder extended its lock while it computed',
      );
    });

    test(
      'a computation that hangs stops extending its lock after a minute',
      () async {
        final counter = _ExtensionCounter(store);
        CacheStore.use(counter);
        final cache = _counter();
        final hung = Completer<_Count>();
        final answered = cache.key('k').getOrSave(() => hung.future);
        await Future<void>.delayed(CacheCapability.lockHold * 0.6);
        expect(
          counter.extensions,
          1,
          reason: 'the holder did not extend at all',
        );
        clock.advance(const Duration(minutes: 1, seconds: 1));
        await Future<void>.delayed(CacheCapability.lockHold * 0.6);
        expect(
          counter.extensions,
          1,
          reason: 'a computation that hangs held its lock for ever',
        );
        hung.complete(const _Count(1));
        await answered;
      },
    );

    test('a failing compute propagates and stores nothing', () async {
      final cache = _counter();
      await expectLater(
        cache.key('k').getOrSave(() async => throw StateError('source down')),
        throwsStateError,
      );
      expect(await cache.key('k').get(), isNull);
    });

    test('an entry its model cannot read is a miss, logged', () async {
      final cache = _counter();
      await _storeEnvelopeUnderK(
        store: store,
        envelope:
            '{"v":{"count":5},"e":${clock.now().add(const Duration(seconds: 30)).millisecondsSinceEpoch},"c":0,"g":"generation-1"}',
      );

      expect(await cache.key('k').get(), isNull);
      expect(
        await cache.key('k').getOrSave(() async => const _Count(6)),
        const _Count(6),
      );
      expect(await cache.key('k').get(), const _Count(6));
      expect(
        log.entries.first['message'],
        'cache entry unreadable, answering as a miss',
      );
    });

    test('a broken store answers a read as a miss, logged', () async {
      CacheStore.use(_BrokenStore());
      final cache = _counter();
      expect(await cache.key('a').get(), isNull);
      expect(await cache.keys(['a']).get(), [null]);
      expect(
        await cache.key('a').getOrSave(() async => const _Count(7)),
        const _Count(7),
      );
      expect(log.entries, isNotEmpty);
      expect(log.entries.every((e) => e['severity'] == 'WARNING'), isTrue);
    });

    test('a broken store throws every write and every invalidation', () async {
      CacheStore.use(_BrokenStore());
      final cache = _counter();
      final refused = throwsA(isA<ValkeyUnavailable>());
      await expectLater(cache.key('a').save(const _Count(1)), refused);
      await expectLater(cache.all.save({'a': const _Count(1)}), refused);
      await expectLater(cache.key('a').delete(), refused);
      await expectLater(cache.keys(['a', 'b']).delete(), refused);
      await expectLater(cache.all.delete(), refused);
    });

    test('a Valkey that refuses the connection fails an invalidation, '
        'not a read', () async {
      final client = await ValkeyClient.initialize(
        ValkeyUrl.parse(raw: 'valkey://127.0.0.1:1?connect_timeout_ms=500'),
      );
      addTearDown(client.dispose);
      CacheStore.use(ValkeyCacheStore(client: client));
      final cache = _counter();
      expect(await cache.key('a').get(), isNull);
      await expectLater(cache.key('a').delete(), throwsA(isA<ValkeyException>()));
    });

    test('an entry close to expiry is refreshed in the background', () async {
      final cache = _counter(
        ttl: const Duration(seconds: 10),
        beta: _betaThatMissesOnceInAMillionRuns,
      );
      expect(
        await cache.key('k').getOrSave(() async {
          clock.advance(const Duration(milliseconds: 10));
          return const _Count(1);
        }),
        const _Count(1),
      );
      clock.advance(const Duration(seconds: 9));
      final refreshed = Completer<void>();
      expect(
        await cache.key('k').getOrSave(() async {
          refreshed.complete();
          return const _Count(2);
        }),
        const _Count(1),
      );
      await refreshed.future;
      expect(await _eventually(read: () => cache.key('k').get(), expected: const _Count(2)), const _Count(2));
    });

    test(
      'an entry past its expiry is a miss though the store keeps it',
      () async {
        final cache = _counter();
        await _storeEnvelopeUnderK(
          store: store,
          envelope:
              '{"v":{"n":5},"e":${clock.now().subtract(const Duration(seconds: 1)).millisecondsSinceEpoch},"c":0,"g":"generation-1"}',
        );
        expect(
          await cache.key('k').get(),
          isNull,
          reason: 'the envelope says it expired, so the stored value is not served',
        );
      },
    );

    test('an entry claiming more life than allowed is brought back', () async {
      final cache = _counter(ttl: const Duration(seconds: 10));
      await _storeEnvelopeUnderK(
        store: store,
        envelope:
            '{"v":{"n":5},"e":${clock.now().add(const Duration(days: 1)).millisecondsSinceEpoch},"c":0,"g":"generation-1"}',
      );
      expect(await cache.key('k').get(), const _Count(5));
      clock.advance(const Duration(seconds: 11));
      expect(await cache.key('k').get(), const _Count(5));
    });

    test('an entry of another generation, or of none, is a miss', () async {
      final cache = _counter();
      final expires = clock.now().add(const Duration(seconds: 30)).millisecondsSinceEpoch;
      await _storeEnvelopeUnderK(
        store: store,
        envelope: '{"v":{"n":5},"e":$expires,"c":0,"g":"generation-0"}',
      );
      expect(await cache.key('k').get(), isNull);
      await _storeEnvelopeUnderK(store: store, envelope: '{"v":{"n":5},"e":$expires,"c":0}');
      expect(
        await cache.key('k').get(),
        isNull,
        reason: 'an entry written before generations existed is cold',
      );
    });

    test('clear empties the namespace in one write, and no other', () async {
      final cache = _counter();
      final other = CacheClientBuilder<_Count>('test:other');
      await cache.all.save({'a': const _Count(1), 'b': const _Count(2)});
      await other.key('a').save(const _Count(3));
      final keysBefore = store.length;

      await cache.all.delete();

      expect(await cache.keys(['a', 'b']).get(), [null, null]);
      expect(await other.key('a').get(), const _Count(3));
      expect(
        store.length,
        keysBefore,
        reason: 'the generation is replaced, no entry is walked or removed',
      );
      await cache.key('a').save(const _Count(4));
      expect(await cache.key('a').get(), const _Count(4));
    });

    test('a fill that read the source before a clear does not land after '
        'it', () async {
      final cache = _counter();
      final reading = Completer<void>();
      final answer = Completer<void>();
      final fill = cache.key('k').getOrSave(() async {
        reading.complete();
        await answer.future;
        return const _Count(1);
      });
      await reading.future;
      await cache.all.delete();
      answer.complete();

      expect(await fill, const _Count(1));
      expect(await cache.key('k').get(), isNull);
    });

    test('refuses a namespace that could collide or a lifetime under 1 s', () {
      for (final key in ['', 'Bad', 'a/b', 'a*', 'with space']) {
        expect(
          () => CacheClientBuilder<_Count>(key),
          throwsArgumentError,
          reason: key,
        );
      }
      expect(
        () => _counter(ttl: const Duration(milliseconds: 500)),
        throwsArgumentError,
      );
    });

    test('keeps its entries the default lifetime unless told otherwise', () {
      final cache = CacheClientBuilder<_Count>('test:default');
      expect(cache.ttl, CacheCapability.defaultTtl);
      expect(cache.beta, 1);
    });

    test('refuses a setting given twice, or once it served a call', () async {
      expect(
        () => _counter()..lifetime(const Duration(minutes: 2)),
        throwsA(isA<DuplicateDeclarationError>()),
      );
      final cache = CacheClientBuilder<_Count>('test:sealed');
      await cache.key('1').get();
      expect(
        () => cache.lifetime(const Duration(minutes: 2)),
        throwsStateError,
      );
    });
  });

  group('DistributedLock', () {
    test('is held by one holder until released or expired', () async {
      final first = DistributedLock(key: 'job', hold: const Duration(seconds: 5));
      final second = DistributedLock(key: 'job', hold: const Duration(seconds: 5));
      expect(await first.claim(), isTrue);
      expect(await second.claim(), isFalse);
      expect(await second.release(), isFalse);
      clock.advance(const Duration(seconds: 6));
      expect(await second.claim(), isTrue);
      expect(await first.release(), isFalse);
    });

    test('writes a value and frees the lock while held, and writes nothing '
        'once lost', () async {
      final lock = DistributedLock(key: 'lock:x', hold: const Duration(seconds: 5));
      final other = DistributedLock(key: 'lock:x', hold: const Duration(seconds: 5));
      expect(await lock.claim(), isTrue);

      expect(
        await lock.releaseAfter(const CacheWrite(key: 'x', value: 'value', ttl: Duration(minutes: 1))),
        isTrue,
      );
      expect(await store.key('x').get(), 'value');
      expect(await other.claim(), isTrue, reason: 'the lock was not freed');
      expect(
        await lock.releaseAfter(const CacheWrite(key: 'x', value: 'later', ttl: Duration(minutes: 1))),
        isFalse,
      );
      expect(await store.key('x').get(), 'value');
    });
  });
}
