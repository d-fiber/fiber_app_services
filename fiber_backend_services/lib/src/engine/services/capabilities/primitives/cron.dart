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
  /// `CRON_INITIALIZE`.
  static const int initialize = 0x2070;

  /// `CRON_TICK`.
  static const int tick = 0x2071;

  /// `CRON_TRIGGER`.
  static const int trigger = 0x2072;

  /// `CRON_SETTLED`.
  static const int settled = 0x2073;

  /// `CRON_START`.
  static const int start = 0x2074;

  /// `CRON_STOP`.
  static const int stop = 0x2075;

  /// `CRON_VIEW`.
  static const int view = 0x2076;

  /// `CRON_DISPOSE`.
  static const int dispose = 0x2077;
}

/// A cron as the scheduler is given it.
final class CronDeclared {
  /// The name, the key of its locks and of its state.
  final String name;

  /// The handle of its schedule (`CronSchedule.handle`), null when it has
  /// none.
  final int? schedule;

  /// How long a try may run.
  final Duration timeout;

  /// How many times a failed occurrence is tried again, none when zero.
  final int retries;

  /// How far before the opening its first occurrence may be.
  final Duration catchUp;

  /// The longest delay of a start after its occurrence, none when zero.
  final Duration jitter;

  /// The cron [name], firing on the schedule of [schedule], null when it has
  /// none, its tries timing out after [timeout], a failed one tried again
  /// [retries] times, its first occurrence up to [catchUp] before the
  /// opening, each start delayed by up to [jitter].
  const CronDeclared({
    required this.name,
    required this.schedule,
    required this.timeout,
    this.retries = 0,
    this.catchUp = Duration.zero,
    this.jitter = Duration.zero,
  });
}

/// Why the scheduler was not opened.
enum CronRefusal {
  /// A concurrency under one.
  concurrency,

  /// A name given twice; [CronRefused.cron] is the place of the second.
  duplicate,

  /// A cron with no schedule.
  unscheduled,

  /// A schedule with no occurrence within thirty years.
  endless,
}

/// A scheduler [CronHandle.initialize] refused, thrown.
final class CronRefused implements Exception {
  /// Why.
  final CronRefusal reason;

  /// The place of the cron it is about, 0 for [CronRefusal.concurrency].
  final int cron;

  /// Refused for [reason], about the cron at [cron].
  const CronRefused({required this.reason, required this.cron});

  @override
  String toString() => 'CronRefused: ${reason.name} (cron $cron)';
}

/// What the store holds of a cron, which [CronHandle.view] reads.
final class CronStored {
  /// Whether it is paused.
  final bool isPaused;

  /// The occurrence of its last try, null when none is recorded.
  final DateTime? last;

  /// A cron paused when [isPaused], whose last try was of [last].
  const CronStored({required this.isPaused, this.last});
}

/// Where a cron stands, as [CronHandle.view] answers.
final class CronView {
  /// The next occurrence on this instance, before any jitter.
  final DateTime next;

  /// Whether the occurrence after the last try should have started more
  /// than two minutes ago.
  final bool isOverdue;

  /// The next occurrence [next], overdue when [isOverdue].
  const CronView({required this.next, required this.isOverdue});
}

/// What the observers of a try hear.
enum CronHeardKind {
  /// The work starts, at [CronHeard.at].
  started,

  /// The work failed, and is tried again at [CronHeard.retryAt].
  retried,

  /// The try ended for good.
  ended,

  /// The try did not run, for [CronHeard.skip].
  skipped,
}

/// How the work of a try ended.
enum CronEnd {
  /// It answered.
  succeeded,

  /// It threw [CronHeard.error].
  failed,

  /// It did not end within the timeout of its cron.
  timedOut,
}

/// News of a try of the cron at [cron], told to the observers of the host.
final class CronHeard {
  /// What it says.
  final CronHeardKind kind;

  /// The place of the cron.
  final int cron;

  /// The occurrence tried.
  final DateTime occurrence;

  /// The number of the try, one for the first.
  final int attempt;

  /// When the work started, for [CronHeardKind.started].
  final DateTime? at;

  /// When the work started, for an end or a retry.
  final DateTime? startedAt;

  /// When the work ended or timed out, for an end or a retry.
  final DateTime? endedAt;

  /// How the work ended, for an end or a retry.
  final CronEnd? end;

  /// When the next try starts, for [CronHeardKind.retried].
  final DateTime? retryAt;

  /// The place of the reason in `CronSkip`, for [CronHeardKind.skipped].
  final int? skip;

  /// What the work or the store threw, if anything.
  final Object? error;

  /// The trace of [error].
  final StackTrace? stackTrace;

  /// The news [kind] of the try [attempt] of [occurrence] of the cron at
  /// [cron].
  const CronHeard({
    required this.kind,
    required this.cron,
    required this.occurrence,
    required this.attempt,
    this.at,
    this.startedAt,
    this.endedAt,
    this.end,
    this.retryAt,
    this.skip,
    this.error,
    this.stackTrace,
  });
}

/// How a line of the crons is written.
enum CronLevel {
  /// Something worth knowing.
  info,

  /// Something that went wrong and may right itself.
  warning,

  /// Something that went wrong.
  error,

  /// A failure, written by what [CronLine.error] is.
  failure,
}

/// A line the scheduler asks the host to log.
final class CronLine {
  /// The scope of the logger, `cron`.
  final String scope;

  /// How it is written.
  final CronLevel level;

  /// What happened.
  final String message;

  /// What it carries, in order.
  final Map<String, Object?> fields;

  /// The error of a failure.
  final Object? error;

  /// The trace of [error].
  final StackTrace? stackTrace;

  /// The line [message] of [scope] as [level], carrying [fields].
  const CronLine({
    required this.scope,
    required this.level,
    required this.message,
    required this.fields,
    this.error,
    this.stackTrace,
  });
}

/// What the scheduler asks of the host that keeps the crons.
abstract interface class CronHost {
  /// The instant on the clock of the host.
  DateTime now();

  /// Takes the lock [key] for [token] for [hold], and answers whether it
  /// holds it.
  Future<bool> claim({required String key, required String token, required Duration hold});

  /// Keeps the lock [key] that [token] holds for [hold] more, and answers
  /// whether it still held it.
  Future<bool> extend({required String key, required String token, required Duration hold});

  /// Gives the lock [key] back while [token] holds it.
  Future<void> release({required String key, required String token});

  /// Whether the cron at [cron] is paused across the fleet.
  Future<bool> isPaused(int cron);

  /// Tells [news] to the observers.
  Future<void> hear(CronHeard news);

  /// Runs the work of the try [attempt] of [occurrence] of the cron at
  /// [cron] as the run [run].
  Future<void> work({required int run, required int cron, required DateTime occurrence, required int attempt});

  /// Asks the work of the run [run] to stop.
  void cancel(int run);

  /// Logs [line].
  void log(CronLine line);
}

/// The scheduler of the crons of a host, run by the engine: when each
/// occurrence and retry is due, the locks that give it to one instance, the
/// tries, their timeouts and their retries. The host keeps the work, the
/// stores and the observers, and gives the time.
///
/// ```dart
/// final scheduler = await CronHandle.initialize(host, concurrency: 20, now: DateTime.now(), crons: crons);
/// ```
final class CronHandle {
  /// The handle in the engine.
  final int _handle;

  /// The host.
  final CronHost _host;

  /// The lane the host serves.
  late final ServiceLane _lane;

  /// The errors the host threw, by token, with their traces, until the
  /// engine reports or lets go of them.
  final Map<int, _Thrown> _errors = {};

  /// The token of the next error.
  int _next = 0;

  /// Whether [dispose] ran.
  bool _isDisposed = false;

  CronHandle._({required this._handle, required int lane, required this._host}) {
    _lane = ServiceMailbox.serve(lane, _serve);
  }

  /// The scheduler of [crons] served by [host], set up at [now], running
  /// at most [concurrency] tries at once and waiting for the observers
  /// [observerLimit] at most each time, ready.
  ///
  /// Throws a [CronRefused] when it cannot be.
  static Future<CronHandle> initialize(
    CronHost host, {
    required int concurrency,
    required DateTime now,
    required List<CronDeclared> crons,
    Duration observerLimit = const Duration(seconds: 30),
  }) async {
    final initialized = kitCall(
      op: _Op.initialize,
      write: (arguments) {
        arguments
          ..u32(concurrency < 0 ? 0 : concurrency)
          ..i64(observerLimit.inMicroseconds)
          ..i64(now.microsecondsSinceEpoch)
          ..u32(crons.length);
        for (final cron in crons) {
          arguments
            ..text(cron.name)
            ..u64(cron.schedule ?? 0)
            ..i64(cron.timeout.inMicroseconds)
            ..u32(cron.retries)
            ..i64(cron.catchUp.inMicroseconds)
            ..i64(cron.jitter.inMicroseconds);
        }
      },
    );
    final outcome = initialized.u8();
    if (outcome == 0) {
      final handle = initialized.u64();
      final lane = initialized.u32();
      initialized.end();
      return CronHandle._(handle: handle, lane: lane, host: host);
    }
    final cron = outcome == 1 ? 0 : initialized.u32();
    initialized.end();
    throw CronRefused(reason: CronRefusal.values[outcome - 1], cron: cron);
  }

  /// Starts every occurrence and every retry due at [now], renews the leases
  /// due, and answers how many it started.
  int tick(DateTime now) {
    final answer = kitCall(
      op: _Op.tick,
      write: (arguments) => arguments
        ..u64(_handle)
        ..i64(now.microsecondsSinceEpoch),
    );
    final started = answer.u32();
    answer.end();
    return started;
  }

  /// Runs the cron at [cron] now, at [now], and answers once its try ends
  /// whether its work ran.
  Future<bool> trigger({required int cron, required DateTime now}) async {
    final answer = await ServiceMailbox.call(
      _Op.trigger,
      (arguments) => arguments
        ..u64(_handle)
        ..u32(cron)
        ..i64(now.microsecondsSinceEpoch),
    );
    answer.u8();
    final isRun = answer.boolean();
    answer.end();
    return isRun;
  }

  /// Waits for every occurrence started so far to end or time out.
  Future<void> settled() async {
    final answer = await ServiceMailbox.call(_Op.settled, (arguments) => arguments.u64(_handle));
    answer
      ..u8()
      ..end();
  }

  /// Starts the loop, which reads [CronHost.now] at each wake.
  void start() => kitCall(op: _Op.start, write: (arguments) => arguments.u64(_handle)).end();

  /// Stops the loop, asks the work running to stop, and waits for it up to
  /// [grace].
  Future<void> stop(Duration grace) async {
    final answer = await ServiceMailbox.call(
      _Op.stop,
      (arguments) => arguments
        ..u64(_handle)
        ..i64(grace.inMicroseconds),
    );
    answer
      ..u8()
      ..end();
  }

  /// Where each cron stands at [now], from what the store holds of each, in
  /// the order of the crons.
  List<CronView> view(DateTime now, List<CronStored> stored) {
    final answer = kitCall(
      op: _Op.view,
      write: (arguments) {
        arguments
          ..u64(_handle)
          ..i64(now.microsecondsSinceEpoch)
          ..u32(stored.length);
        for (final cron in stored) {
          arguments.u8(cron.isPaused ? 1 : 0);
          final last = cron.last;
          arguments.u8(last != null ? 1 : 0);
          if (last != null) arguments.i64(last.microsecondsSinceEpoch);
        }
      },
    );
    final views = [
      for (var left = answer.u32(); left > 0; left--)
        CronView(next: _instant(answer.i64()), isOverdue: answer.boolean()),
    ];
    answer.end();
    return views;
  }

  /// Whether [dispose] ran.
  bool get isDisposed => _isDisposed;

  /// Lets go of the scheduler and of its lane; it must be stopped. Does
  /// nothing the second time.
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _lane.leave();
    kitCall(op: _Op.dispose, write: (arguments) => arguments.u64(_handle)).end();
    _errors.clear();
  }

  static DateTime _instant(int micros) => DateTime.fromMicrosecondsSinceEpoch(micros, isUtc: true);

  /// The error and trace of the cause [reader] holds, taken out of the
  /// errors kept.
  _Thrown _cause(KitReader reader) {
    switch (reader.u8()) {
      case 0:
        final token = reader.u32();
        final text = reader.text();
        return _errors.remove(token) ?? _Thrown(error: StateError(text), stackTrace: StackTrace.current);
      case 1:
        return _Thrown(error: StateError('a statement failed'), stackTrace: StackTrace.current);
      case 2:
        return _Thrown(error: FormatException(reader.text()), stackTrace: StackTrace.current);
      default:
        return _Thrown(
          error: TimeoutException('Future not completed', Duration(microseconds: reader.i64())),
          stackTrace: StackTrace.current,
        );
    }
  }

  int _keep({required Object error, required StackTrace stackTrace}) {
    final token = ++_next;
    _errors[token] = _Thrown(error: error, stackTrace: stackTrace);
    return token;
  }

  Future<List<int>> _serve(ServiceTask task) async {
    final reader = KitReader(task.payload);
    final answer = KitWriter();
    final kind = reader.u8();
    try {
      switch (kind) {
        case 0:
          answer
            ..u8(0)
            ..i64(_host.now().microsecondsSinceEpoch);
        case 1:
          final isHeld = await _host.claim(
            key: reader.text(),
            token: reader.text(),
            hold: Duration(microseconds: reader.i64()),
          );
          answer
            ..u8(0)
            ..u8(isHeld ? 1 : 0)
            ..i64(_host.now().microsecondsSinceEpoch);
        case 2:
          final isHeld = await _host.extend(
            key: reader.text(),
            token: reader.text(),
            hold: Duration(microseconds: reader.i64()),
          );
          answer
            ..u8(0)
            ..u8(isHeld ? 1 : 0);
        case 3:
          await _host.release(key: reader.text(), token: reader.text());
          answer.u8(0);
        case 4:
          final isPaused = await _host.isPaused(reader.u32());
          answer
            ..u8(0)
            ..u8(isPaused ? 1 : 0);
        case 5:
          await _host.hear(_news(reader));
          answer.u8(0);
        case 6:
          final run = reader.u64();
          final cron = reader.u32();
          final occurrence = _instant(reader.i64());
          final attempt = reader.u32();
          answer.u8(0);
          try {
            await _host.work(run: run, cron: cron, occurrence: occurrence, attempt: attempt);
            answer
              ..i64(_host.now().microsecondsSinceEpoch)
              ..u8(0);
          } on Object catch (error, stackTrace) {
            answer
              ..i64(_host.now().microsecondsSinceEpoch)
              ..u8(1)
              ..u32(_keep(error: error, stackTrace: stackTrace))
              ..text('$error');
          }
        case 7:
          _host.cancel(reader.u64());
          answer.u8(0);
        case 8:
          _host.log(_line(reader));
          answer.u8(0);
        default:
          for (var left = reader.u32(); left > 0; left--) {
            _errors.remove(reader.u32());
          }
          answer.u8(0);
      }
      return answer.finish();
    } on Object catch (error, stackTrace) {
      return (KitWriter()
            ..u8(1)
            ..u32(_keep(error: error, stackTrace: stackTrace))
            ..text('$error'))
          .finish();
    }
  }

  /// The news [reader] holds.
  CronHeard _news(KitReader reader) {
    final kind = CronHeardKind.values[reader.u8()];
    final cron = reader.u32();
    final occurrence = _instant(reader.i64());
    final attempt = reader.u32();
    switch (kind) {
      case CronHeardKind.started:
        return CronHeard(kind: kind, cron: cron, occurrence: occurrence, attempt: attempt, at: _instant(reader.i64()));
      case CronHeardKind.retried || CronHeardKind.ended:
        final startedAt = _instant(reader.i64());
        final endedAt = _instant(reader.i64());
        final end = CronEnd.values[reader.u8()];
        final thrown = end == CronEnd.failed ? _cause(reader) : null;
        final retryAt = kind == CronHeardKind.retried ? _instant(reader.i64()) : null;
        return CronHeard(
          kind: kind,
          cron: cron,
          occurrence: occurrence,
          attempt: attempt,
          startedAt: startedAt,
          endedAt: endedAt,
          end: end,
          retryAt: retryAt,
          error: thrown?.error,
          stackTrace: thrown?.stackTrace,
        );
      case CronHeardKind.skipped:
        final skip = reader.u8();
        final thrown = reader.boolean() ? _cause(reader) : null;
        return CronHeard(
          kind: kind,
          cron: cron,
          occurrence: occurrence,
          attempt: attempt,
          skip: skip,
          error: thrown?.error,
          stackTrace: thrown?.stackTrace,
        );
    }
  }

  /// The line [reader] holds.
  CronLine _line(KitReader reader) {
    final scope = reader.text();
    final level = reader.u8();
    final thrown = level == 4 ? _cause(reader) : null;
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
    return CronLine(
      scope: scope,
      level: CronLevel.values[level - 1],
      message: message,
      fields: fields,
      error: thrown?.error,
      stackTrace: thrown?.stackTrace,
    );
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
