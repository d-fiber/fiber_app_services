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
  /// `BOARD_INITIALIZE`.
  static const int initialize = 0x2090;

  /// `BOARD_JOIN`.
  static const int join = 0x2091;

  /// `BOARD_TRACK`.
  static const int track = 0x2092;

  /// `BOARD_LEAVE`.
  static const int leave = 0x2093;

  /// `BOARD_RENEW`.
  static const int renew = 0x2094;

  /// `BOARD_HOLDING`.
  static const int holding = 0x2095;

  /// `BOARD_DISPOSE`.
  static const int dispose = 0x2096;

  /// `BOARD_RELEASE`.
  static const int release = 0x2097;

  /// `REALTIME_ROUTE`.
  static const int route = 0x2098;

  /// `REALTIME_REPLAY`.
  static const int replay = 0x2099;

  /// `REALTIME_EVENT_CHECK`.
  static const int eventCheck = 0x209A;

  /// `REALTIME_CHANGE`.
  static const int change = 0x209B;
}

/// How a line of the board is written.
enum PresenceLevel {
  /// Something worth knowing.
  info,

  /// Something that went wrong, which the board went on without.
  warning,

  /// Something that went wrong.
  error,
}

/// A line the board asks its host to write, such as a renewal that could
/// not hold the presences of a topic.
final class PresenceLine {
  /// The scope of the logger, `realtime`.
  final String scope;

  /// How it is written.
  final PresenceLevel level;

  /// What happened.
  final String message;

  /// What it carries, in order.
  final Map<String, Object?> fields;

  /// The line [message] of [scope] as [level], carrying [fields].
  const PresenceLine({required this.scope, required this.level, required this.message, required this.fields});
}

/// Where the board holds and tells presences: the transport of a bus and
/// its log.
///
/// Each method runs in the zone of the call of the board it serves. The
/// board reads the wall clock itself, so a field lapses a lease after the
/// call that wrote it, as the engine saw it.
abstract interface class PresenceHost {
  /// Holds [fields], JSON texts by the reference of their socket, on
  /// [topic], the whole topic kept [keep] long unless held again.
  Future<void> hold({required String topic, required Map<String, String> fields, required Duration keep});

  /// The fields held on [topic], by reference.
  Future<Map<String, String>> presenceOn(String topic);

  /// Removes the presence of the socket [reference] from [topic], and
  /// answers whether this removal took it.
  Future<bool> drop({required String topic, required String reference});

  /// Tells [payload], a change of who is on [topic], to every instance.
  Future<void> publish({required String topic, required String payload});

  /// Writes [line].
  void log(PresenceLine line);
}

/// A presence on a topic, as a join answers it.
final class PresenceMember {
  /// The socket that holds it.
  final String reference;

  /// Whose presence it is.
  final String key;

  /// Its state, as JSON.
  final String state;

  /// The presence of [key] with [state] held by the socket [reference].
  const PresenceMember({required this.reference, required this.key, required this.state});
}

/// Whether the sockets of a host hold a presence, and how often the host
/// renews them while they do.
final class PresenceHolding {
  /// Whether a socket holds a presence.
  final bool isHolding;

  /// How often the host renews them.
  final Duration renewal;

  /// Holding when [isHolding], renewed every [renewal].
  const PresenceHolding({required this.isHolding, required this.renewal});
}

/// The presences the sockets of a host hold, kept in the engine: what a
/// socket joins, tracks and leaves, and the renewal that holds them again
/// before their lease runs out and removes those another instance let
/// lapse.
///
/// The engine asks the [PresenceHost] given at [PresenceBoardHandle.initialize]
/// through the tasks of a lane, served while a call is in flight. An error
/// the host throws during a join, a track or a leave is thrown again to its
/// caller as it was thrown; one during a renewal is logged.
///
/// ```dart
/// final board = await PresenceBoardHandle.initialize(host);
/// final members = await board.join(reference: 'r1', topic: 'room:7', key: 'ann', state: 'null');
/// if (board.holding().isHolding) startRenewing();
/// ```
final class PresenceBoardHandle {
  /// Lets go of the board of a handle nobody holds any more.
  static final Finalizer<int> _released = Finalizer(_release);

  /// The handle in the engine.
  final int _handle;

  /// The lane of its tasks.
  final int _lane;

  /// Where presences are held and told.
  final PresenceHost _host;

  /// The lane served while calls are in flight.
  ServiceLane? _served;

  /// The zone each call in flight started in, by number.
  final Map<int, Zone> _calls = {};

  /// The errors the host threw during each call, by token.
  final Map<int, Map<int, _Thrown>> _thrown = {};

  /// The number of the next call.
  int _next = 0;

  /// The token of the next error.
  int _token = 0;

  PresenceBoardHandle._({required this._handle, required this._lane, required this._host});

  /// A board served by [host], ready.
  static Future<PresenceBoardHandle> initialize(PresenceHost host) async {
    final initialized = kitCall(op: _Op.initialize, write: (_) {});
    final handle = initialized.u64();
    final lane = initialized.u32();
    initialized.end();
    final board = PresenceBoardHandle._(handle: handle, lane: lane, host: host);
    _released.attach(board, handle, detach: board);
    return board;
  }

  /// Holds the presence of [key] with [state], encoded as JSON, on [topic]
  /// for the socket [reference], tells its arrival and answers who is on
  /// the topic now, this socket included.
  ///
  /// Throws what the host threw.
  Future<List<PresenceMember>> join({
    required String reference,
    required String topic,
    required String key,
    required String state,
  }) async {
    final answer = await _run(
      op: _Op.join,
      write: (number, arguments) => arguments
        ..u64(_handle)
        ..u32(number)
        ..text(reference)
        ..text(topic)
        ..text(key)
        ..text(state),
    );
    final members = [
      for (var left = answer.u32(); left > 0; left--)
        PresenceMember(reference: answer.text(), key: answer.text(), state: answer.text()),
    ];
    answer.end();
    return members;
  }

  /// Replaces the state of the presence of [reference] by [state], encoded
  /// as JSON, and tells it; nothing for a socket that holds none.
  ///
  /// Throws what the host threw.
  Future<void> track({required String reference, required String state}) async {
    final answer = await _run(
      op: _Op.track,
      write: (number, arguments) => arguments
        ..u64(_handle)
        ..u32(number)
        ..text(reference)
        ..text(state),
    );
    answer.end();
  }

  /// Removes the presence of [reference] and tells its departure; nothing
  /// for a socket that holds none.
  ///
  /// Throws what the host threw.
  Future<void> leave(String reference) async {
    final answer = await _run(
      op: _Op.leave,
      write: (number, arguments) => arguments
        ..u64(_handle)
        ..u32(number)
        ..text(reference),
    );
    answer.end();
  }

  /// Holds every presence again and removes the lapsed ones of their
  /// topics, or waits for the renewal under way; a failure is logged.
  Future<void> renew() async {
    final number = ++_next;
    _begin(number);
    try {
      final answer = await ServiceMailbox.call(
        _Op.renew,
        (arguments) => arguments
          ..u64(_handle)
          ..u32(number),
      );
      answer
        ..u8()
        ..end();
    } finally {
      _end(number);
    }
  }

  /// Whether a socket holds a presence now, and how often they are
  /// renewed.
  PresenceHolding holding() {
    final answer = kitCall(op: _Op.holding, write: (arguments) => arguments.u64(_handle));
    final holding = PresenceHolding(
      isHolding: answer.boolean(),
      renewal: Duration(milliseconds: answer.u64()),
    );
    answer.end();
    return holding;
  }

  /// Lets go of every presence; they lapse within the lease, and a renewal
  /// under way goes on. [release] then drops the board.
  void dispose() => kitCall(op: _Op.dispose, write: (arguments) => arguments.u64(_handle)).end();

  /// Drops the board in the engine; the handle is of no use after.
  void release() {
    _released.detach(this);
    _release(_handle);
  }

  static void _release(int handle) => kitCall(op: _Op.release, write: (arguments) => arguments.u64(handle)).end();

  /// Runs the operation [op] that answers an outcome, its arguments written
  /// by [write] with the number of the call, and throws the error of the
  /// host it answers.
  Future<KitReader> _run({required int op, required void Function(int number, KitWriter arguments) write}) async {
    final number = ++_next;
    _begin(number);
    try {
      final answer = await ServiceMailbox.call(op, (arguments) => write(number, arguments));
      answer.u8();
      if (answer.u8() == 0) return answer;
      final token = answer.u32();
      final text = answer.text();
      answer.end();
      final thrown = _thrown[number]?[token];
      if (thrown == null) throw StateError(text);
      Error.throwWithStackTrace(thrown.error, thrown.stackTrace);
    } finally {
      _end(number);
    }
  }

  void _begin(int number) {
    _calls[number] = Zone.current;
    _served ??= ServiceMailbox.serve(_lane, _task);
  }

  void _end(int number) {
    _calls.remove(number);
    _thrown.remove(number);
    if (_calls.isNotEmpty) return;
    _served?.leave();
    _served = null;
  }

  Future<List<int>> _task(ServiceTask task) {
    final reader = KitReader(task.payload);
    final kind = reader.u8();
    final number = reader.u32();
    final zone = _calls[number];
    if (zone == null) {
      return Future.value(
        _failed(number: number, error: StateError('The call $number of the board ended.'), stackTrace: null),
      );
    }
    return zone.run(() => _serveTask(kind: kind, number: number, reader: reader));
  }

  Future<List<int>> _serveTask({required int kind, required int number, required KitReader reader}) async {
    final answer = KitWriter()..u8(0);
    try {
      switch (kind) {
        case 0:
          final topic = reader.text();
          final keep = Duration(milliseconds: reader.u64());
          final fields = <String, String>{
            for (var left = reader.u32(); left > 0; left--) reader.text(): reader.text(),
          };
          await _host.hold(topic: topic, fields: fields, keep: keep);
        case 1:
          final fields = await _host.presenceOn(reader.text());
          answer.u32(fields.length);
          for (final MapEntry(:key, :value) in fields.entries) {
            answer
              ..text(key)
              ..text(value);
          }
        case 2:
          answer.u8(await _host.drop(topic: reader.text(), reference: reader.text()) ? 1 : 0);
        case 3:
          await _host.publish(topic: reader.text(), payload: reader.text());
        default:
          _host.log(_line(reader));
      }
      return answer.finish();
    } on Object catch (error, stackTrace) {
      return _failed(number: number, error: error, stackTrace: stackTrace);
    }
  }

  /// The answer of a task of the call [number] that threw [error] at
  /// [stackTrace], kept for the call until it ends.
  List<int> _failed({required int number, required Object error, required StackTrace? stackTrace}) {
    final token = ++_token;
    _thrown.putIfAbsent(number, () => {})[token] = _Thrown(error: error, stackTrace: stackTrace ?? StackTrace.current);
    return (KitWriter()
          ..u8(1)
          ..u32(token)
          ..text('$error'))
        .finish();
  }

  /// The line [reader] holds.
  static PresenceLine _line(KitReader reader) {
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
    return PresenceLine(scope: scope, level: PresenceLevel.values[level - 1], message: message, fields: fields);
  }
}

final class _Thrown {
  /// The error.
  final Object error;

  /// Where it was thrown.
  final StackTrace stackTrace;

  /// The error [error], thrown at [stackTrace].
  const _Thrown({required this.error, required this.stackTrace});
}

/// How an event goes out: over the largest size ([isTooLarge], with
/// [limit]), as it is, or kept among the last [keep] events of its family.
final class RealtimeRoute {
  /// Whether the event is over the largest size and does not go out.
  final bool isTooLarge;

  /// The largest size of an event once encoded, in bytes, when it is over.
  final int limit;

  /// How many events its family keeps, null when it goes out as it is.
  final int? keep;

  /// The route of an event.
  const RealtimeRoute({this.isTooLarge = false, this.limit = 0, this.keep});
}

/// How the event [payload] goes out, for a family that keeps its events
/// when [isKept].
///
/// ```dart
/// realtimeRoute(payload: '{"done":true}', isKept: true).keep; // 10000
/// ```
RealtimeRoute realtimeRoute({required String payload, required bool isKept}) {
  final answer = kitCall(
    op: _Op.route,
    write: (arguments) => arguments
      ..text(payload)
      ..u8(isKept ? 1 : 0),
  );
  final route = switch (answer.u8()) {
    0 => RealtimeRoute(isTooLarge: true, limit: answer.u32()),
    1 => const RealtimeRoute(),
    _ => RealtimeRoute(keep: answer.u64()),
  };
  answer.end();
  return route;
}

/// The most events a client whose last event was at [after] reads of a
/// family that keeps its events [keep] long, at [now], or null when it
/// missed some and reads the state again: the family keeps none, [after]
/// is not a place or is older than what the family keeps.
///
/// ```dart
/// realtimeReplayLimit(after: '1761000000000-0', keep: const Duration(hours: 1), now: DateTime.now());
/// ```
int? realtimeReplayLimit({required String after, required Duration? keep, required DateTime now}) {
  final answer = kitCall(
    op: _Op.replay,
    write: (arguments) => arguments
      ..u8(keep == null ? 0 : 1)
      ..i64(keep?.inMilliseconds ?? 0)
      ..text(after)
      ..i64(now.millisecondsSinceEpoch),
  );
  final limit = answer.u8() == 0 ? null : answer.u32();
  answer.end();
  return limit;
}

/// Whether [payload], an event that came in, is one JSON value.
///
/// ```dart
/// isRealtimeEvent('1,"type":"error"'); // false
/// ```
bool isRealtimeEvent(String payload) {
  final answer = kitCall(op: _Op.eventCheck, write: (arguments) => arguments.text(payload));
  final isJson = answer.boolean();
  answer.end();
  return isJson;
}

/// A change of presence that came in: the socket [reference] of [key]
/// joined with [state], or left when [state] is null.
final class PresenceHeard {
  /// The socket.
  final String reference;

  /// Whose presence it is.
  final String key;

  /// Its state as JSON for a join, null for a leave.
  final String? state;

  /// The change of [reference] under [key].
  const PresenceHeard({required this.reference, required this.key, this.state});
}

/// What the change [payload] that came in reads as, or null when it is not
/// one or is too large.
PresenceHeard? readPresenceHeard(String payload) {
  final answer = kitCall(op: _Op.change, write: (arguments) => arguments.text(payload));
  final heard = switch (answer.u8()) {
    1 => PresenceHeard(reference: answer.text(), key: answer.text(), state: answer.text()),
    2 => PresenceHeard(reference: answer.text(), key: answer.text()),
    _ => null,
  };
  answer.end();
  return heard;
}
