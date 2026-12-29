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

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';
import 'package:fiber_backend_services/src/engine/services/call/mailbox.dart';

abstract final class _Op {
  /// `CACHE_INITIALIZE`.
  static const int initialize = 0x2080;

  /// `CACHE_KEYS`.
  static const int keys = 0x2081;

  /// `CACHE_LOOK`.
  static const int look = 0x2082;

  /// `CACHE_CLEARING`.
  static const int clearing = 0x2083;

  /// `CACHE_FILL`.
  static const int fill = 0x2084;

  /// `CACHE_REFRESH`.
  static const int refresh = 0x2085;

  /// `CACHE_SET`.
  static const int set = 0x2086;
}

/// What a read serves of one entry, as [CacheHandle.look] answers.
final class CacheLook {
  /// The JSON of the value, null on a miss.
  final String? json;

  /// Whether the read computes the value again before it expires.
  final bool isRefreshDue;

  /// A miss when [json] is null, otherwise the JSON of the value served,
  /// computed again in the background when [isRefreshDue].
  const CacheLook({this.json, this.isRefreshDue = false});
}

/// The write that empties a namespace, as [CacheHandle.clearing] answers:
/// a new [generation] under [key], for [life].
final class CacheClearing {
  /// The key of the generation of the namespace.
  final String key;

  /// The new generation.
  final String generation;

  /// How long it lives.
  final Duration life;

  /// The write of [generation] under [key] for [life].
  const CacheClearing({required this.key, required this.generation, required this.life});
}

/// How a line of the cache is written.
enum CacheLevel {
  /// Something worth knowing.
  info,

  /// Something that went wrong, which the cache went on without.
  warning,

  /// Something that went wrong.
  error,
}

/// A line the cache asks its host to log.
final class CacheLine {
  /// The scope of the logger, `cache`.
  final String scope;

  /// How it is written.
  final CacheLevel level;

  /// What happened.
  final String message;

  /// What it carries, in order.
  final Map<String, Object?> fields;

  /// The line [message] of [scope] as [level], carrying [fields].
  const CacheLine({required this.scope, required this.level, required this.message, required this.fields});
}

/// What one call of a cache asks of its host: the store, the clock, the
/// model and the computation of the caller, and its log.
///
/// The engine decides; each step runs in the zone the call started in, so
/// that a computation reads what its caller set there.
abstract interface class CacheCall {
  /// The instant on the clock of the host.
  DateTime now();

  /// The texts under [keys], in order, in one round trip.
  Future<List<String?>> read(List<String> keys);

  /// The text under [key].
  Future<String?> get(String key);

  /// Writes [token] under [key] for [hold] when nothing is there, and
  /// answers whether it did.
  Future<bool> claim({required String key, required String token, required Duration hold});

  /// Removes [key] while it holds [token], and answers whether it did.
  Future<bool> release({required String key, required String token});

  /// Holds [key] for [hold] from now while it holds [token], and answers
  /// whether it did.
  Future<bool> extend({required String key, required String token, required Duration hold});

  /// Writes [text] under [entryKey] for [ttl] and removes [key], in one
  /// step, while [key] holds [token], and answers whether it did.
  Future<bool> releaseAfter({
    required String entryKey,
    required String text,
    required Duration ttl,
    required String key,
    required String token,
  });

  /// Removes [keys].
  Future<void> delete(List<String> keys);

  /// Writes each text of [texts] under its key, for the lifetime of the
  /// same place in [lifetimes].
  Future<void> save({required Map<String, String> texts, required List<Duration> lifetimes});

  /// The value of the caller, computed.
  Future<Object> compute();

  /// The JSON of [value], a value [compute] answered.
  String encode(Object value);

  /// The value [json] holds for the model of the caller, or null when the
  /// model cannot read it, which the host logs.
  Object? decode(String json);

  /// Logs [line].
  void log(CacheLine line);
}

/// The cache of this isolate in the engine: where the entries, locks and
/// generations of a namespace live, what a read serves, and how a missing
/// or ageing value is computed once for the fleet.
///
/// A read asks the store itself and lets [look] say what it serves; a
/// value that missed is filled by the engine ([fill]), which asks the
/// store, the computation and the model of the call through the tasks of a
/// lane, served while a call is in flight. Each isolate has one cache,
/// set up on its first use.
///
/// ```dart
/// final keys = CacheHandle.keys('profiles', ['7']);
/// ```
abstract final class CacheHandle {
  /// The cache of this isolate, or null before its first use.
  static _Cache? _current;

  /// The cache of this isolate, set up on first use.
  static _Cache get _cache => _current ??= _Cache._initialize();

  /// The keys of [ids] in [namespace]: for a read, the generation of the
  /// namespace then the entry of each id; for a removal ([isRemoval]), the
  /// lock of each id then its entry.
  static List<String> keys({required String namespace, required List<String> ids, bool isRemoval = false}) =>
      _cache.keys(namespace: namespace, ids: ids, isRemoval: isRemoval);

  /// What a read at [now] serves of each of [entries], its namespace in
  /// [generation], for a cache whose lifetime is [ttl]; when
  /// [isRefreshAsked], whether each hit computes its value again early
  /// with the eagerness [beta].
  static List<CacheLook> look({
    required DateTime now,
    required Duration ttl,
    required String? generation,
    required List<String?> entries,
    bool isRefreshAsked = false,
    double beta = 0,
  }) => _cache.look(
    now: now,
    ttl: ttl,
    generation: generation,
    entries: entries,
    isRefreshAsked: isRefreshAsked,
    beta: beta,
  );

  /// The write that empties [namespace] at [now].
  static CacheClearing clearing(String namespace, DateTime now) => _cache.clearing(namespace: namespace, now: now);

  /// The value of [id] in [namespace], which missed at [now] in the
  /// generation [seen]: computed by [call] once for the callers of this
  /// isolate within fifty milliseconds and once for the fleet while the
  /// lock of the key is held, or read once another instance wrote it.
  ///
  /// Throws what the computation or the store threw, as it was thrown.
  static Future<Object> fill(
    CacheCall call, {
    required String namespace,
    required String id,
    required Duration ttl,
    required DateTime now,
    required String? seen,
  }) => _cache.fill(call: call, namespace: namespace, id: id, ttl: ttl, now: now, seen: seen);

  /// Computes [id] in [namespace] again with [call], read at [now] in the
  /// generation [seen], while the lock of the key is free, once for the
  /// callers of this isolate; a failure is logged, since the current value
  /// is still served.
  static Future<void> refresh({
    required CacheCall call,
    required String namespace,
    required String id,
    required Duration ttl,
    required DateTime now,
    required String? seen,
  }) => _cache.refresh(call: call, namespace: namespace, id: id, ttl: ttl, now: now, seen: seen);

  /// Writes the JSON of each value of [values] under its id in
  /// [namespace], at [now], for [ttl] and its jitter, in the generation of
  /// the namespace, once the locks of the ids are removed.
  ///
  /// Throws what the store threw, as it was thrown.
  static Future<void> save(
    CacheCall call, {
    required String namespace,
    required Duration ttl,
    required DateTime now,
    required Map<String, String> values,
  }) => _cache.save(call: call, namespace: namespace, ttl: ttl, now: now, values: values);
}

/// The cache of one isolate, behind [CacheHandle].
final class _Cache {
  /// The handle in the engine.
  final int _handle;

  /// The lane of its tasks.
  final int _lane;

  /// The lane served while calls are in flight, with its mailbox.
  ServiceLane? _served;

  /// The calls in flight, by number, with the zone each started in.
  final Map<int, _Running> _calls = {};

  /// The number of the next call.
  int _next = 0;

  /// The values and errors kept for the engine, by token.
  final Map<int, _Kept> _kept = {};

  /// The token of the next value or error.
  int _token = 0;

  _Cache({required this._handle, required this._lane});

  factory _Cache._initialize() {
    final initialized = kitCall(op: _Op.initialize, write: (_) {});
    final handle = initialized.u64();
    final lane = initialized.u32();
    initialized.end();
    return _Cache(handle: handle, lane: lane);
  }

  /// The keys of [ids] in [namespace]: for a read, the generation of the
  /// namespace then the entry of each id; for a removal ([isRemoval]), the
  /// lock of each id then its entry.
  List<String> keys({required String namespace, required List<String> ids, bool isRemoval = false}) {
    final answer = kitCall(
      op: _Op.keys,
      write: (arguments) {
        arguments
          ..text(namespace)
          ..u8(isRemoval ? 1 : 0)
          ..u32(ids.length);
        for (final id in ids) {
          arguments.text(id);
        }
      },
    );
    final keys = [for (var left = answer.u32(); left > 0; left--) answer.text()];
    answer.end();
    return keys;
  }

  /// What a read at [now] serves of each of [entries], its namespace in
  /// [generation], for a cache whose lifetime is [ttl]; when
  /// [isRefreshAsked], whether each hit computes its value again early
  /// with the eagerness [beta].
  List<CacheLook> look({
    required DateTime now,
    required Duration ttl,
    required String? generation,
    required List<String?> entries,
    bool isRefreshAsked = false,
    double beta = 0,
  }) {
    final answer = kitCall(
      op: _Op.look,
      write: (arguments) {
        arguments
          ..i64(now.microsecondsSinceEpoch)
          ..i64(ttl.inMicroseconds)
          ..u8(isRefreshAsked ? 1 : 0)
          ..f64(beta)
          ..optionalText(generation)
          ..u32(entries.length);
        for (final entry in entries) {
          arguments.optionalText(entry);
        }
      },
    );
    final looks = [
      for (var left = answer.u32(); left > 0; left--)
        if (answer.u8() == 0) const CacheLook() else CacheLook(json: answer.text(), isRefreshDue: answer.boolean()),
    ];
    answer.end();
    return looks;
  }

  /// The write that empties [namespace] at [now].
  CacheClearing clearing({required String namespace, required DateTime now}) {
    final answer = kitCall(
      op: _Op.clearing,
      write: (arguments) => arguments
        ..text(namespace)
        ..i64(now.microsecondsSinceEpoch),
    );
    final clearing = CacheClearing(
      key: answer.text(),
      generation: answer.text(),
      life: Duration(microseconds: answer.i64()),
    );
    answer.end();
    return clearing;
  }

  /// The value of [id] in [namespace], which missed at [now] in the
  /// generation [seen]: computed by [call] once for the callers of this
  /// isolate within fifty milliseconds and once for the fleet while the
  /// lock of the key is held, or read once another instance wrote it.
  ///
  /// Throws what the computation or the store threw, as it was thrown.
  Future<Object> fill({
    required CacheCall call,
    required String namespace,
    required String id,
    required Duration ttl,
    required DateTime now,
    required String? seen,
  }) async {
    final answer = await _run(
      call: call,
      op: _Op.fill,
      write: (number, arguments) => arguments
        ..u64(_handle)
        ..u32(number)
        ..text(namespace)
        ..text(id)
        ..i64(ttl.inMicroseconds)
        ..i64(now.microsecondsSinceEpoch)
        ..optionalText(seen),
    );
    answer.u8();
    if (answer.u8() == 0) {
      final token = answer.u32();
      final callers = answer.u32();
      answer.end();
      return _take(token: token, callers: callers)!.value!;
    }
    final token = answer.u32();
    final text = answer.text();
    final callers = answer.u32();
    answer.end();
    _throw(
      kept: _take(token: token, callers: callers),
      text: text,
    );
  }

  /// Computes [id] in [namespace] again with [call], read at [now] in the
  /// generation [seen], while the lock of the key is free, once for the
  /// callers of this isolate; a failure is logged, since the current value
  /// is still served.
  Future<void> refresh({
    required CacheCall call,
    required String namespace,
    required String id,
    required Duration ttl,
    required DateTime now,
    required String? seen,
  }) async {
    final answer = await _run(
      call: call,
      op: _Op.refresh,
      write: (number, arguments) => arguments
        ..u64(_handle)
        ..u32(number)
        ..text(namespace)
        ..text(id)
        ..i64(ttl.inMicroseconds)
        ..i64(now.microsecondsSinceEpoch)
        ..optionalText(seen),
    );
    answer
      ..u8()
      ..end();
  }

  /// Writes the JSON of each value of [values], as [CacheHandle.save] says.
  Future<void> save({
    required CacheCall call,
    required String namespace,
    required Duration ttl,
    required DateTime now,
    required Map<String, String> values,
  }) async {
    final answer = await _run(
      call: call,
      op: _Op.set,
      write: (number, arguments) {
        arguments
          ..u64(_handle)
          ..u32(number)
          ..text(namespace)
          ..i64(ttl.inMicroseconds)
          ..i64(now.microsecondsSinceEpoch)
          ..u32(values.length);
        for (final MapEntry(:key, :value) in values.entries) {
          arguments
            ..text(key)
            ..text(value);
        }
      },
    );
    answer.u8();
    if (answer.u8() == 0) {
      answer.end();
      return;
    }
    final token = answer.u32();
    final text = answer.text();
    answer.end();
    _throw(
      kept: _take(token: token, callers: 1),
      text: text,
    );
  }

  /// Runs the operation [op] for [call], its arguments written by [write]
  /// with the number of the call, serving the lane while it is in flight.
  Future<KitReader> _run({
    required CacheCall call,
    required int op,
    required void Function(int number, KitWriter arguments) write,
  }) async {
    final number = ++_next;
    _calls[number] = _Running(call: call, zone: Zone.current);
    if (_calls.length == 1) _serve();
    try {
      return await ServiceMailbox.call(op, (arguments) => write(number, arguments));
    } finally {
      _calls.remove(number);
      if (_calls.isEmpty) _leave();
    }
  }

  void _serve() {
    if (_served != null) return;
    _served = ServiceMailbox.serve(_lane, _task);
  }

  void _leave() {
    _served?.leave();
    _served = null;
  }

  int _keep(_Kept kept) {
    final token = ++_token;
    _kept[token] = kept;
    return token;
  }

  /// What is kept under [token], let go of once each of its [callers] took
  /// it.
  _Kept? _take({required int token, required int callers}) {
    final kept = _kept[token];
    if (kept == null) return null;
    final left = (kept.left ?? callers) - 1;
    kept.left = left;
    if (left <= 0) _kept.remove(token);
    return kept;
  }

  /// Throws the error [kept] holds, or a [StateError] saying [text] when the
  /// engine failed before the host threw anything.
  Never _throw({required _Kept? kept, required String text}) {
    final error = kept?.error;
    if (error == null) throw StateError(text);
    Error.throwWithStackTrace(error, kept!.stackTrace ?? StackTrace.current);
  }

  /// The answer of the failure [error], thrown at [stackTrace]: whether
  /// the cache answers it for itself, the token it is kept under, and its
  /// text.
  void _writeFailure({required KitWriter answer, required Object error, required StackTrace stackTrace}) => answer
    ..u8(error is Exception ? 1 : 0)
    ..u32(_keep(_Kept.error(error: error, stackTrace: stackTrace)))
    ..text('$error');

  Future<List<int>> _task(ServiceTask task) {
    final reader = KitReader(task.payload);
    final kind = reader.u8();
    final running = _calls[reader.u32()];
    if (kind == 12 || running == null) {
      if (kind == 12) {
        for (var left = reader.u32(); left > 0; left--) {
          _kept.remove(reader.u32());
        }
      }
      return Future.value(const [0]);
    }
    return running.zone.run(() => _serveTask(kind: kind, reader: reader, call: running.call));
  }

  Future<List<int>> _serveTask({required int kind, required KitReader reader, required CacheCall call}) async {
    final answer = KitWriter();
    try {
      switch (kind) {
        case 0:
          answer
            ..u8(0)
            ..i64(call.now().microsecondsSinceEpoch);
        case 1:
          final keys = [for (var left = reader.u32(); left > 0; left--) reader.text()];
          final texts = await call.read(keys);
          answer
            ..u8(0)
            ..u32(texts.length);
          for (final text in texts) {
            answer.u8(text == null ? 0 : 1);
            if (text != null) answer.text(text);
          }
          answer.i64(call.now().microsecondsSinceEpoch);
        case 2:
          final text = await call.get(reader.text());
          answer
            ..u8(0)
            ..u8(text == null ? 0 : 1);
          if (text != null) answer.text(text);
        case 3:
          _flag(
            answer: answer,
            isSet: await call.claim(
              key: reader.text(),
              token: reader.text(),
              hold: Duration(microseconds: reader.i64()),
            ),
          );
        case 4:
          _flag(
            answer: answer,
            isSet: await call.release(key: reader.text(), token: reader.text()),
          );
        case 5:
          _flag(
            answer: answer,
            isSet: await call.extend(
              key: reader.text(),
              token: reader.text(),
              hold: Duration(microseconds: reader.i64()),
            ),
          );
        case 6:
          _flag(
            answer: answer,
            isSet: await call.releaseAfter(
              entryKey: reader.text(),
              text: reader.text(),
              ttl: Duration(microseconds: reader.i64()),
              key: reader.text(),
              token: reader.text(),
            ),
          );
        case 7:
          await call.delete([for (var left = reader.u32(); left > 0; left--) reader.text()]);
          answer.u8(0);
        case 8:
          final texts = <String, String>{};
          final lifetimes = <Duration>[];
          for (var left = reader.u32(); left > 0; left--) {
            texts[reader.text()] = reader.text();
            lifetimes.add(Duration(microseconds: reader.i64()));
          }
          await call.save(texts: texts, lifetimes: lifetimes);
          answer.u8(0);
        case 9:
          final isJsonAsked = reader.boolean();
          final value = await call.compute();
          answer
            ..u8(0)
            ..u32(_keep(_Kept.value(value)))
            ..i64(call.now().microsecondsSinceEpoch);
          if (isJsonAsked) {
            try {
              final json = call.encode(value);
              answer
                ..u8(0)
                ..text(json);
            } on Object catch (error, stackTrace) {
              answer.u8(1);
              _writeFailure(answer: answer, error: error, stackTrace: stackTrace);
            }
          }
        case 10:
          final value = call.decode(reader.text());
          answer
            ..u8(0)
            ..u8(value == null ? 0 : 1);
          if (value != null) answer.u32(_keep(_Kept.value(value)));
        default:
          call.log(_line(reader));
          answer.u8(0);
      }
      return answer.finish();
    } on Object catch (error, stackTrace) {
      final failed = KitWriter()..u8(1);
      _writeFailure(answer: failed, error: error, stackTrace: stackTrace);
      return failed.finish();
    }
  }

  static void _flag({required KitWriter answer, required bool isSet}) => answer
    ..u8(0)
    ..u8(isSet ? 1 : 0);

  /// The line [reader] holds.
  static CacheLine _line(KitReader reader) {
    final scope = reader.text();
    final level = reader.u8();
    final message = reader.text();
    final fields = <String, Object?>{
      for (var left = reader.u32(); left > 0; left--)
        reader.text(): switch (reader.u8()) {
          0 => null,
          1 => reader.i64(),
          2 => reader.f64(),
          _ => reader.text(),
        },
    };
    return CacheLine(scope: scope, level: CacheLevel.values[level - 1], message: message, fields: fields);
  }
}

final class _Running {
  /// The call.
  final CacheCall call;

  /// The zone it started in.
  final Zone zone;

  /// The call [call], started in [zone].
  const _Running({required this.call, required this.zone});
}

final class _Kept {
  /// The value.
  final Object? value;

  /// The error.
  final Object? error;

  /// Where it was thrown.
  final StackTrace? stackTrace;

  /// How many callers have yet to take it, unknown until the first does.
  int? left;

  /// A value the host answered.
  _Kept.value(this.value) : error = null, stackTrace = null;

  /// An error the host threw at [stackTrace].
  _Kept.error({required Object this.error, required this.stackTrace}) : value = null;
}
