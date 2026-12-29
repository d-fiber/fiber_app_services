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

import 'package:fiber_backend_services/src/cache/cache_capability.dart';
import 'package:fiber_backend_services/src/cache/cache_store.dart';
import 'package:fiber_backend_services/src/diagnostics/logging/logger.dart';
import 'package:fiber_backend_services/src/engine/services.dart' show CacheCall, CacheHandle, CacheLevel, CacheLine;
import 'package:fiber_backend_services/src/support/declaration_seal.dart';
import 'package:fiber_backend_services/src/types/errors/programming_error.dart';
import 'package:fiber_backend_services/src/types/models/json_model.dart';
import 'package:fiber_backend_services/src/types/values/clock.dart';

/// The log every cache writes its store failures to.
const Logger _log = Logger('cache');

/// The shape of a namespace: lower-case letters, digits, `:`, `_` and `-`,
/// up to a hundred characters, starting with a letter or a digit.
final RegExp _namespaceShape = RegExp(r'^[a-z0-9][a-z0-9:_-]{0,99}$');

/// A shared cache: one namespace, one model, one lifetime.
///
/// A value that costs a query or a call to compute is kept in the store of
/// [CacheStore.current], Valkey in production, so that every instance reads
/// it instead of computing it again. A cache is an optimisation, never a
/// dependency: when the store fails a read, the failure is logged as a
/// warning and the call behaves as a miss, so the source answers instead.
/// A write or an invalidation that fails throws: a `delete` that failed in
/// silence after the source changed would leave the old value served for
/// the rest of its lifetime.
///
/// Beyond `key(id).get()` and `key(id).save(value)`, each mechanism answers a problem met under load:
///
/// - an entry lives under `c:{<namespace>/<id>}`, never `<namespace>:<id>`,
///   since a namespace may itself hold colons, and the store puts the
///   prefix of the project before it (`CacheCapability.initialize`);
/// - `all.delete()` empties a namespace in one write, whatever its size: each
///   entry carries the generation of its namespace it was written in, and
///   a clear draws a new one, so that every older entry reads as a miss;
/// - every lifetime gets 0 to 10 % on top, so that entries written in the
///   same second do not all expire in the same second;
/// - `key(id).getOrSave(compute)` runs one computation per key for this process and, through a
///   lock held `CacheCapability.lockHold`, one for the whole fleet: the
///   other instances wait for its value instead of computing it again,
///   unless it takes longer than that;
/// - an entry close to its expiry is recomputed by a reader drawn at random
///   while the old value keeps being served, so nobody waits for an expiry.
///
/// The engine decides all of it (`CacheHandle` of the engine): the
/// keys, which entry a read serves and when it is computed again, the
/// computations shared by the callers of a key, the lock and the wait, and
/// the generation an entry is written in. This class reads and writes the
/// store, reads the model and runs the computation where the engine asks.
///
/// A value is a [JsonModel]: it is stored as its `toJson()` and read back
/// by `Models.read`, which `Services.initialize()` fills with every model of
/// `lib/`, so a cache needs no code to encode or decode. A list or a count
/// is kept in a model that wraps it. An entry its model can no longer read,
/// written before a deploy that changed the model, is a miss.
///
/// A project declares it in its `scribe.xml`, under a name whose
/// kebab case names the namespace: the generator of `scribe_cli` writes
/// `Cache.profiles` in `lib/gen/capabilities/cache.dart`, a
/// [CacheClientBuilder] given its settings by cascade and typed as this
/// class, so a route reads and writes entries and cannot
/// change the lifetime. Declaring a cache opens nothing; the store is read
/// at each call, and `CacheCapability.initialize` makes Valkey that store.
///
/// ```dart
/// final profiles = CacheClientBuilder<Profile>('profiles')
///   ..lifetime(const Duration(minutes: 5));
///
/// final profile = await Cache.profiles.key(id).getOrSave(() => loadProfile(id));
/// ```
final class CacheClient<T extends JsonModel> {
  /// The namespace of every key of this cache.
  final String namespace;

  /// The lifetime of [CacheClientBuilder.lifetime], or null while
  /// unwritten.
  Duration? _ttl;

  /// The eagerness of [CacheClientBuilder.earlyRefresh], or null while
  /// unwritten.
  double? _beta;

  /// The guard that refuses a setting given twice, or once this cache
  /// served a call.
  late final DeclarationSeal _seal = DeclarationSeal(
    kind: 'cache',
    name: namespace,
    sealed: 'is in use',
  );

  /// A cache of the namespace [namespace], which only
  /// [CacheClientBuilder.new] builds.
  ///
  /// Throws an [ArgumentError] when [namespace] is not lower-case letters,
  /// digits, `:`, `_` or `-`, up to a hundred characters.
  CacheClient._(this.namespace) {
    if (!_namespaceShape.hasMatch(namespace)) {
      throw ArgumentError.value(namespace, 'namespace', 'is not a cache namespace');
    }
  }

  /// The lifetime of an entry, before jitter.
  Duration get ttl => _ttl ?? CacheCapability.defaultTtl;

  /// How eagerly entries are refreshed before they expire.
  double get beta => _beta ?? 1;

  /// The entry under [id], which [CacheKey.get] reads, [CacheKey.save]
  /// writes, [CacheKey.delete] removes and [CacheKey.getOrSave] reads or
  /// computes.
  CacheKey<T> key(String id) => CacheKey<T>._(cache: this, id: id);

  /// The entries under [ids], which [CacheKeys.get] reads and
  /// [CacheKeys.delete] removes, each in one round trip.
  CacheKeys<T> keys(List<String> ids) => CacheKeys<T>._(cache: this, ids: ids);

  /// Every entry of this namespace, which [CacheNamespace.save] writes
  /// several at once and [CacheNamespace.delete] clears.
  CacheNamespace<T> get all => CacheNamespace<T>._(this);

  /// The values under [ids], in order, in one round trip, as
  /// [CacheKeys.get] says.
  Future<List<T?>> _read(List<String> ids) async {
    _seal.seal();
    final List<String?> texts;
    try {
      texts = await CacheStore.current.keys(CacheHandle.keys(namespace: namespace, ids: ids)).get();
    } on Exception catch (error) {
      _failed(operation: 'read', error: error);
      return List.filled(ids.length, null);
    }
    final looks = CacheHandle.look(
      now: Clock.now(),
      ttl: ttl,
      generation: texts.first,
      entries: texts.sublist(1),
    );
    return looks
        .map(
          (look) => switch (look.json) {
            null => null,
            final json => _decode(json),
          },
        )
        .toList();
  }

  /// Stores every value of [values], as [CacheNamespace.save] says.
  Future<void> _save(Map<String, T> values) async {
    _seal.seal();
    final jsons = {
      for (final MapEntry(key: id, :value) in values.entries) id: jsonEncode(value.toJson()),
    };
    await CacheHandle.save(
      _Call(cache: this, compute: null),
      namespace: namespace,
      ttl: ttl,
      now: Clock.now(),
      values: jsons,
    );
  }

  /// Removes the entries under [ids], as [CacheKeys.delete] says.
  Future<void> _delete(List<String> ids) {
    _seal.seal();
    return CacheStore.current.keys(CacheHandle.keys(namespace: namespace, ids: ids, isRemoval: true)).delete();
  }

  /// The value under [id], or [compute]'s, as [CacheKey.getOrSave] says.
  Future<T> _getOrSave({required String id, required Future<T> Function() compute}) async {
    _seal.seal();
    String? generation;
    String? text;
    try {
      final texts = await CacheStore.current.keys(CacheHandle.keys(namespace: namespace, ids: [id])).get();
      generation = texts[0];
      text = texts[1];
    } on Exception catch (error) {
      _failed(operation: 'read', error: error);
    }
    final look = CacheHandle.look(
      now: Clock.now(),
      ttl: ttl,
      generation: generation,
      entries: [text],
      isRefreshAsked: true,
      beta: beta,
    ).single;
    if (look.json case final json?) {
      if (_decode(json) case final cached?) {
        if (look.isRefreshDue) {
          unawaited(
            CacheHandle.refresh(
              call: _Call(cache: this, compute: compute),
              namespace: namespace,
              id: id,
              ttl: ttl,
              now: Clock.now(),
              seen: generation,
            ).catchError(_refreshFailed),
          );
        }
        return cached;
      }
    }
    final value = await CacheHandle.fill(
      _Call(cache: this, compute: compute),
      namespace: namespace,
      id: id,
      ttl: ttl,
      now: Clock.now(),
      seen: generation,
    );
    return value as T;
  }

  /// Clears this namespace, as [CacheNamespace.delete] says.
  Future<void> _clear() {
    _seal.seal();
    final clearing = CacheHandle.clearing(namespace, Clock.now());
    return CacheStore.current.key(clearing.key).save(clearing.generation, ttl: clearing.life);
  }

  /// The model the JSON [json] holds, or null when its model cannot read
  /// it, which is logged: an entry written before a deploy that changed the
  /// model is a miss, not a failure of the call.
  T? _decode(String json) {
    try {
      return Models.read<T>(jsonDecode(json));
    } on FormatException catch (error) {
      _log.warning(
        message: 'cache entry unreadable, answering as a miss',
        fields: {'cache_key': namespace, 'reason': error.message},
      );
      return null;
    }
  }

  /// Logs as a warning that a refresh could not even start, such as when
  /// the mailbox of the engine is closed.
  void _refreshFailed(Object error) => _log.warning(
    message: 'early refresh failed, the current value is still served',
    fields: {'cache_key': namespace, 'reason': '$error'},
  );

  /// Logs as a warning that the store failed [operation] with [error].
  void _failed({required String operation, required Object error}) => _log.warning(
    message: 'cache store failed, answering as a miss',
    fields: {'cache_key': namespace, 'operation': operation, 'reason': '$error'},
  );
}

/// One call of a cache, as the engine reaches it: the store of
/// [CacheStore.current], the clock, the model of the cache and the
/// computation of the caller.
final class _Call<T extends JsonModel> implements CacheCall {
  /// The cache of the call.
  final CacheClient<T> cache;

  /// The computation of the caller, null for a write.
  final Future<T> Function()? _compute;

  /// A call of [cache], computing with [_compute] when it computes.
  _Call({required this.cache, required this._compute});

  @override
  DateTime now() => Clock.now();

  @override
  Future<List<String?>> read(List<String> keys) => CacheStore.current.keys(keys).get();

  @override
  Future<String?> get(String key) => CacheStore.current.key(key).get();

  @override
  Future<bool> claim({required String key, required String token, required Duration hold}) =>
      CacheStore.current.claim(key: key, token: token, hold: hold);

  @override
  Future<bool> release({required String key, required String token}) =>
      CacheStore.current.release(key: key, token: token);

  @override
  Future<bool> extend({required String key, required String token, required Duration hold}) =>
      CacheStore.current.extend(key: key, token: token, hold: hold);

  @override
  Future<bool> releaseAfter({
    required String entryKey,
    required String text,
    required Duration ttl,
    required String key,
    required String token,
  }) => CacheStore.current.releaseAfter(
    write: CacheWrite(key: entryKey, value: text, ttl: ttl),
    key: key,
    token: token,
  );

  @override
  Future<void> delete(List<String> keys) => CacheStore.current.keys(keys).delete();

  @override
  Future<void> save({required Map<String, String> texts, required List<Duration> lifetimes}) {
    var index = 0;
    return CacheStore.current.all.save([
      for (final MapEntry(:key, :value) in texts.entries) CacheWrite(key: key, value: value, ttl: lifetimes[index++]),
    ]);
  }

  @override
  Future<Object> compute() => _compute!();

  @override
  String encode(Object value) => jsonEncode((value as T).toJson());

  @override
  Object? decode(String json) => cache._decode(json);

  @override
  void log(CacheLine line) {
    final logger = Logger(line.scope);
    switch (line.level) {
      case CacheLevel.info:
        logger.info(message: line.message, fields: line.fields);
      case CacheLevel.warning:
        logger.warning(message: line.message, fields: line.fields);
      case CacheLevel.error:
        logger.error(message: line.message, fields: line.fields);
    }
  }
}

/// The settings of a cache, which its declaration writes by cascade before
/// the cache serves its first call.
///
/// A lifetime belongs to the declaration of a cache, written once where the
/// namespace is named, not to the route that reads an entry: a route that
/// changed it would change it for every instance and every other route. The
/// generated member gives this builder its settings and is typed as the
/// [CacheClient] it is, so it offers the reads and the writes and none of
/// the settings.
///
/// The generated code builds it with the namespace only, and its settings
/// call [lifetime] and [earlyRefresh], each at most once. A setting given
/// twice, or once the cache served a call, is refused.
///
/// ```dart
/// final profiles = CacheClientBuilder<Profile>('profiles')
///   ..lifetime(const Duration(minutes: 5))
///   ..earlyRefresh(2);
/// ```
final class CacheClientBuilder<T extends JsonModel> extends CacheClient<T> {
  /// The settings of the cache of the namespace [namespace], which the generated
  /// code passes.
  ///
  /// Throws an [ArgumentError] when [namespace] is not lower-case letters,
  /// digits, `:`, `_` or `-`, up to a hundred characters.
  CacheClientBuilder(super.namespace) : super._();

  /// Keeps each entry [ttl], `CacheCapability.defaultTtl` without this
  /// call.
  ///
  /// ```dart
  /// c..lifetime(const Duration(minutes: 5));
  /// ```
  ///
  /// Throws an [ArgumentError] for a lifetime under a second, a
  /// [DuplicateDeclarationError] for a second one, and a [StateError] once
  /// this cache served a call.
  void lifetime(Duration ttl) {
    _seal.check(setting: 'lifetime', current: _ttl);
    if (ttl < const Duration(seconds: 1)) {
      throw ArgumentError.value(ttl, 'ttl', 'must be at least a second');
    }
    _ttl = ttl;
  }

  /// Tunes how eagerly an entry close to its expiry is recomputed, by
  /// [beta]: 1 without this call, more to recompute earlier, zero to never
  /// recompute before the expiry.
  ///
  /// ```dart
  /// c..earlyRefresh(0);
  /// ```
  ///
  /// Throws an [ArgumentError] for a negative [beta], a
  /// [DuplicateDeclarationError] for a second one, and a [StateError] once
  /// this cache served a call.
  void earlyRefresh(double beta) {
    _seal.check(setting: 'early refresh', current: _beta);
    if (beta < 0) throw ArgumentError.value(beta, 'beta', 'is negative');
    _beta = beta;
  }
}

/// The entry of a [CacheClient] under one id, as [CacheClient.key] selects
/// it.
final class CacheKey<T extends JsonModel> {
  /// The cache the entry belongs to.
  final CacheClient<T> _cache;

  /// The id of the entry in its namespace.
  final String _id;

  /// The entry `id` of [_cache].
  const CacheKey._({required this._cache, required this._id});

  /// The value of the entry, or `null` on a miss.
  ///
  /// The entry and the generation of the namespace are read together, in
  /// one round trip.
  Future<T?> get() async => (await _cache._read([_id])).single;

  /// Stores [value] in the entry.
  ///
  /// The lock of the entry is removed first, so that a [getOrSave]
  /// computing it from what the source held before cannot write its value
  /// over this one. It costs two round trips. Throws what the store throws:
  /// a write that failed leaves the previous value in place, so the caller
  /// has to learn of it.
  Future<void> save(T value) => _cache._save({_id: value});

  /// Removes the entry, as `keys([id]).delete()` does.
  Future<void> delete() => _cache._delete([_id]);

  /// The value of the entry, computed by [compute] and stored on a miss.
  ///
  /// One computation runs per key at a time across the fleet, as long as it
  /// lasts less than `CacheCapability.lockHold`: a caller on another instance
  /// waits up to that long for its value, and computes only when the lock frees
  /// without a value or expires. An entry near its expiry is refreshed in the
  /// background by a reader drawn at random, while the current value is
  /// answered. A failure of [compute] propagates; a failure of the store does
  /// not, and the value computed is then answered without being kept.
  ///
  /// A value computed while the entry of the entry was removed or set, by
  /// [delete], [save] or `all.delete()`, is answered to this caller but not
  /// written: it was read from the source before the change.
  ///
  /// ```dart
  /// final profile = await Cache.profiles.key(id).getOrSave(() => loadProfile(id));
  /// ```
  Future<T> getOrSave(Future<T> Function() compute) => _cache._getOrSave(id: _id, compute: compute);
}

/// The entries of a [CacheClient] under several ids, as [CacheClient.keys]
/// selects them.
final class CacheKeys<T extends JsonModel> {
  /// The cache the entries belong to.
  final CacheClient<T> _cache;

  /// The ids of the entries in their namespace.
  final List<String> _ids;

  /// The entries `ids` of [_cache].
  const CacheKeys._({required this._cache, required this._ids});

  /// The values of the entries, in the order of their ids, in one round
  /// trip; `null` for a miss.
  Future<List<T?>> get() => _cache._read(_ids);

  /// Removes the entries.
  ///
  /// A route removes the entries a write made stale, right after the write.
  /// The lock of each id goes with its entry, before it, so that a
  /// `getOrSave` that read the source before the write cannot put its stale
  /// value back once the removal is done.
  ///
  /// The failure of the store is thrown, never logged and swallowed: a
  /// removal that failed in silence would leave the stale value served
  /// until it expires, up to the whole lifetime of the cache, while a
  /// thrown one makes the route answer an error its client retries.
  ///
  /// ```dart
  /// await todos.update(todo);
  /// await Cache.stats.keys([todo.ownerId]).delete();
  /// ```
  Future<void> delete() => _cache._delete(_ids);
}

/// Every entry of a [CacheClient], as [CacheClient.all] selects them.
final class CacheNamespace<T extends JsonModel> {
  /// The cache of the namespace.
  final CacheClient<T> _cache;

  /// Every entry of [_cache].
  const CacheNamespace._(this._cache);

  /// Stores every value of [values], by id, in two round trips whatever
  /// their number: the locks are removed while the generation of the
  /// namespace is read, then the values are written in that generation.
  ///
  /// Throws what the store throws, as `key(id).save(value)` does.
  Future<void> save(Map<String, T> values) => _cache._save(values);

  /// Removes every entry of the namespace, in one write whatever its size.
  ///
  /// A new generation is drawn for the namespace, and every entry written
  /// in an older one reads as a miss from then on, including the value of
  /// a `getOrSave` that was computing during the clear. Nothing is walked,
  /// so a clear costs the same on a namespace of ten entries or ten
  /// million, and touches nothing outside this namespace and this project.
  /// The old entries stay in the store, unread, until their lifetime ends.
  ///
  /// Throws what the store throws, as `keys(ids).delete()` does.
  ///
  /// ```dart
  /// await Cache.stats.all.delete();
  /// ```
  Future<void> delete() => _cache._clear();
}
