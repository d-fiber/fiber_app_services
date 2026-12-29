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
import 'dart:convert';

import 'package:fiber_backend_services/src/engine/services.dart';
import 'package:test/test.dart';

final DateTime _nine = DateTime.utc(2026, 10, 1, 9);

final class _Refused implements Exception {
  final String what;

  const _Refused(this.what);

  @override
  String toString() => '$what refused';
}

final class _Value {
  final int n;

  const _Value(this.n);
}

final class _Call implements CacheCall {
  final Map<String, String> store;
  final int value;
  final Error? failure;
  final Set<String> refused = {};
  final List<String> lines = [];
  final List<Object?> zones = [];
  int computed = 0;

  _Call({required this.store, this.value = 1, this.failure});

  void _check(String what) {
    if (refused.contains(what)) throw _Refused(what);
  }

  @override
  DateTime now() => _nine;

  @override
  Future<List<String?>> read(List<String> keys) async {
    _check('read');
    return keys.map((key) => store[key]).toList();
  }

  @override
  Future<String?> get(String key) async => store[key];

  @override
  Future<bool> claim({required String key, required String token, required Duration hold}) async {
    _check('claim');
    if (store.containsKey(key)) return false;
    store[key] = token;
    return true;
  }

  @override
  Future<bool> release({required String key, required String token}) async {
    if (store[key] != token) return false;
    store.remove(key);
    return true;
  }

  @override
  Future<bool> extend({required String key, required String token, required Duration hold}) async =>
      store[key] == token;

  @override
  Future<bool> releaseAfter({
    required String entryKey,
    required String text,
    required Duration ttl,
    required String key,
    required String token,
  }) async {
    if (store[key] != token) return false;
    store
      ..[entryKey] = text
      ..remove(key);
    return true;
  }

  @override
  Future<void> delete(List<String> keys) async {
    _check('delete');
    keys.forEach(store.remove);
  }

  @override
  Future<void> save({required Map<String, String> texts, required List<Duration> lifetimes}) async =>
      store.addAll(texts);

  @override
  Future<Object> compute() async {
    computed++;
    zones.add(Zone.current[#request]);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    if (failure case final failure?) throw failure;
    return _Value(value);
  }

  @override
  String encode(Object value) => jsonEncode({'n': (value as _Value).n});

  @override
  Object? decode(String json) => switch (jsonDecode(json)) {
    {'n': final int n} => _Value(n),
    _ => null,
  };

  @override
  void log(CacheLine line) => lines.add('${line.level.name} ${line.message} ${line.fields['operation'] ?? ''}');
}

Future<Object> _fill({required _Call call, String id = '1', String? seen}) => CacheHandle.fill(
  call,
  namespace: 'ns',
  id: id,
  ttl: const Duration(minutes: 1),
  now: _nine,
  seen: seen,
);

void main() {
  test('names the generation and the entries to read, and each lock before its entry to remove', () {
    final read = CacheHandle.keys(namespace: 'todos', ids: ['7', '8']);
    final removed = CacheHandle.keys(namespace: 'todos', ids: ['7'], isRemoval: true);

    expect(read, ['g:todos', 'c:{todos/7}', 'c:{todos/8}']);
    expect(removed, ['l:{todos/7}', 'c:{todos/7}']);
  });

  test('serves an entry of the generation of its namespace, and misses the others', () {
    final store = <String, String>{};
    final call = _Call(store: store);

    final looks = CacheHandle.look(
      now: _nine,
      ttl: const Duration(minutes: 1),
      generation: null,
      entries: [null, '{"v":{"n":1},"e":0,"c":0,"g":"g"}'],
    );
    final writes = CacheHandle.save(
      call,
      namespace: 'ns',
      ttl: const Duration(minutes: 1),
      now: _nine,
      values: {'1': '{"n":1}'},
    );

    expect(looks.map((look) => look.json).toList(), [null, null]);
    return writes.then((_) {
      final served = CacheHandle.look(
        now: _nine,
        ttl: const Duration(minutes: 1),
        generation: store['g:ns'],
        entries: [store['c:{ns/1}']],
      );
      expect(served.single.json, '{"n":1}');
      expect(served.single.isRefreshDue, isFalse);
    });
  });

  test('computes once for the callers of a key, in the zone of the first, and writes the value', () async {
    final store = <String, String>{};
    final first = _Call(store: store, value: 7);
    final second = _Call(store: store, value: 8);

    final values = await Future.wait([
      runZoned(() => _fill(call: first), zoneValues: {#request: 'first'}),
      runZoned(() => _fill(call: second), zoneValues: {#request: 'second'}),
    ]);

    expect(values.map((value) => (value as _Value).n).toList(), [7, 7]);
    expect(identical(values[0], values[1]), isTrue);
    expect(first.computed + second.computed, 1);
    expect(first.zones, ['first']);
    expect(store['c:{ns/1}'], contains('"v":{"n":7}'));
    expect(store.containsKey('l:{ns/1}'), isFalse);
  });

  test('throws the very error of the computation, and gives the lock back', () async {
    final store = <String, String>{};
    final failure = StateError('source down');
    final call = _Call(store: store, failure: failure);

    final thrown = await _fill(call: call, id: '2').then<Object?>((_) => null, onError: (Object error) => error);

    expect(identical(thrown, failure), isTrue);
    expect(store.containsKey('l:{ns/2}'), isFalse);
    expect(store.containsKey('c:{ns/2}'), isFalse);
  });

  test('computes without the lock when the store refuses it, and logs why', () async {
    final store = <String, String>{};
    final call = _Call(store: store, value: 3)..refused.add('claim');

    final value = await _fill(call: call, id: '3');

    expect((value as _Value).n, 3);
    expect(call.lines, ['warning cache store failed, answering as a miss lock']);
    expect(store.containsKey('c:{ns/3}'), isFalse);
  });

  test('throws the exception of the store a write met', () async {
    final call = _Call(store: {})..refused.add('delete');

    final writes = CacheHandle.save(
      call,
      namespace: 'ns',
      ttl: const Duration(minutes: 1),
      now: _nine,
      values: {'4': '{"n":4}'},
    );

    await expectLater(writes, throwsA(isA<_Refused>()));
  });

  test('draws a new generation to empty a namespace', () {
    final first = CacheHandle.clearing('ns', _nine);
    final second = CacheHandle.clearing('ns', _nine);

    expect(first.key, 'g:ns');
    expect(first.generation, isNot(second.generation));
    expect(first.life, const Duration(days: 3650));
  });
}
