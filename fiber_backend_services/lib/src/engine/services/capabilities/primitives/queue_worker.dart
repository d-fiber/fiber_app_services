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

/// The operations of the workers, `0x2050` to `0x205F`.
abstract final class _Op {
  /// `QUEUE_WORKER_INITIALIZE`.
  static const int initialize = 0x2050;

  /// `QUEUE_WORKER_START`.
  static const int start = 0x2051;

  /// `QUEUE_WORKER_STOP`.
  static const int stop = 0x2052;

  /// `QUEUE_WORKER_TURN`.
  static const int turn = 0x2053;

  /// `QUEUE_WORKER_SETTLED`.
  static const int settled = 0x2054;

  /// `QUEUE_WORKER_ENDED`.
  static const int ended = 0x2055;

  /// `QUEUE_WORKER_DISPOSE`.
  static const int dispose = 0x2056;
}

/// How the host writes a [QueueWorkerLine].
enum QueueLineStyle {
  /// The line of a step that failed: a warning with the text of the
  /// failure as its `reason` for an [Exception], an error with its trace
  /// for anything else.
  failure,

  /// The line of a step that failed, a warning with the text of the
  /// failure as its `reason` whatever it is.
  reason,

  /// A line of information, written as it is.
  info,

  /// An error line, written as it is.
  error,
}

/// A line the worker asks the host to write, now or when the step it goes
/// with fails.
final class QueueWorkerLine {
  /// How the host writes it.
  final QueueLineStyle style;

  /// What happened.
  final String message;

  /// What it carries, in order.
  final Map<String, Object?> fields;

  /// The text of the error a plain line carries, if any.
  final String? error;

  /// The line [message] written as [style], with [fields] and the text of
  /// an [error].
  const QueueWorkerLine({required this.style, required this.message, required this.fields, this.error});

  /// The line [reader] holds next, or null for none.
  static QueueWorkerLine? _read(KitReader reader) {
    final style = reader.u8();
    if (style == 0) return null;
    final message = reader.text();
    final fields = <String, Object?>{};
    for (var left = reader.u32(); left > 0; left--) {
      final name = reader.text();
      fields[name] = reader.u8() == 0 ? reader.text() : reader.i64();
    }
    return QueueWorkerLine(
      style: QueueLineStyle.values[style - 1],
      message: message,
      fields: fields,
      error: reader.optionalText(),
    );
  }
}

/// How a message ends without its handler, or after it failed.
sealed class QueueSettlement {
  /// A settlement.
  const QueueSettlement();

  /// Writes this settlement as the engine reads it.
  void _write(KitWriter answer);
}

/// A job parked at [attempt] for [delay], then acknowledged.
final class QueueParked extends QueueSettlement {
  /// The attempt it runs at next.
  final int attempt;

  /// How long it waits.
  final Duration delay;

  /// The job parked at [attempt] for [delay].
  const QueueParked({required this.attempt, required this.delay});

  @override
  void _write(KitWriter answer) => answer
    ..u8(1)
    ..u32(attempt)
    ..i64(delay.inMilliseconds);
}

/// A job published to the dead letters for [reason], then acknowledged.
final class QueueBuried extends QueueSettlement {
  /// Why it died.
  final String reason;

  /// The job buried for [reason].
  const QueueBuried(this.reason);

  @override
  void _write(KitWriter answer) => answer
    ..u8(2)
    ..text(reason);
}

/// What the host says of a message before its group runs: null when it
/// runs, or how it ends.
final class QueueAdmission {
  /// How it ends, null when it runs.
  final QueueSettlement? settlement;

  /// Whether the loop receives nothing until the delay of [settlement] is
  /// over.
  final bool isHoldingQueue;

  /// A message that runs.
  const QueueAdmission.ready() : settlement = null, isHoldingQueue = false;

  /// A message that ends as [settlement] without running, the whole queue
  /// waiting for its delay when [isHoldingQueue].
  const QueueAdmission.settled({required QueueSettlement this.settlement, this.isHoldingQueue = false});
}

/// What a worker asks of the code of the project: the broker, the delayed
/// jobs, the reading of each job and its handler.
///
/// Each message is named by the number [receive] gave it. A step that
/// fails writes the line it was handed, if any, then throws: the worker
/// leaves the message to the broker.
abstract interface class QueueWorkerHost {
  /// At most [max] messages, hidden for [lease], waiting up to [wait] for
  /// one, as the numbers this host gives them.
  Future<List<int>> receive(int max, Duration lease, Duration wait, QueueWorkerLine? line);

  /// Hides [id] for one more [lease].
  Future<void> extend({required int id, required Duration lease, required QueueWorkerLine line});

  /// Removes [id] from its queue for good.
  Future<void> acknowledge({required int id, required QueueWorkerLine line});

  /// Publishes [id] to the dead letters when [isDead], or back to its own
  /// queue at the attempt of this delivery.
  Future<void> publish({required int id, required bool isDead, required QueueWorkerLine line});

  /// Parks the job of [id] at [attempt] for [delay].
  Future<void> park({required int id, required int attempt, required Duration delay, required QueueWorkerLine line});

  /// Writes [line].
  void log(QueueWorkerLine line);

  /// Forgets [ids], which no step names again.
  void forget(List<int> ids);

  /// What becomes of each of [ids] before its group runs, in order.
  Future<List<QueueAdmission>> admit(List<int> ids);

  /// Runs the handler on [ids], throwing what it threw.
  Future<void> run(List<int> ids);

  /// How each of [ids] ends after its handler threw [error], or ran past
  /// the timeout, which is a `TimeoutException`.
  List<QueueSettlement> failed({required List<int> ids, required Object error, required StackTrace stackTrace});
}

/// The worker of one queue in the engine: its loop, its leases and the
/// order in which it settles each message, the steps reaching its host
/// through the lane of the worker.
///
/// ```dart
/// final worker = await QueueWorkerHandle.initialize(host, queue: 'mail', concurrency: 2, size: 1,
///     lease: const Duration(minutes: 1), wait: const Duration(seconds: 5),
///     timeout: const Duration(minutes: 5));
/// await worker.turn(Duration.zero);
/// await worker.settled();
/// worker.dispose();
/// ```
final class QueueWorkerHandle {
  /// The number of the worker in Rust.
  final int _handle;

  /// What the steps reach.
  final QueueWorkerHost _host;

  /// The longest a handler runs before its attempt counts as failed.
  final Duration _timeout;

  /// The lane whose tasks this isolate runs.
  late final ServiceLane _lane;

  /// Whether [dispose] dropped the worker.
  bool _isDisposed = false;

  QueueWorkerHandle._({required this._handle, required int lane, required this._host, required this._timeout}) {
    _lane = ServiceMailbox.serve(lane, _serve);
  }

  /// A worker of [queue] running up to [concurrency] handlers of [size]
  /// messages, hiding them for [lease], waiting up to [wait] in a receive
  /// of its loop, and counting a handler past [timeout] as failed, ready.
  static Future<QueueWorkerHandle> initialize({
    required QueueWorkerHost host,
    required String queue,
    required int concurrency,
    required int size,
    required Duration lease,
    required Duration wait,
    required Duration timeout,
  }) async {
    final initialized = kitCall(
      op: _Op.initialize,
      write: (arguments) => arguments
        ..text(queue)
        ..u32(concurrency)
        ..u32(size)
        ..i64(lease.inMilliseconds)
        ..i64(wait.inMilliseconds)
        ..i64(timeout.inMilliseconds),
    );
    final handle = initialized.u64();
    final lane = initialized.u32();
    initialized.end();
    return QueueWorkerHandle._(handle: handle, lane: lane, host: host, timeout: timeout);
  }

  /// Whether [dispose] dropped the worker.
  bool get isDisposed => _isDisposed;

  /// Runs the loop until [stop]; does nothing when it runs already.
  void start() => unawaited(_call(op: _Op.start, write: (_) {}));

  /// Stops the loop, and waits up to [grace] for it and the handlers
  /// running.
  Future<void> stop(Duration grace) => _call(op: _Op.stop, write: (arguments) => arguments.i64(grace.inMilliseconds));

  /// Runs one turn, waiting up to [wait] for a first message, and answers
  /// how many came, or null when the receive failed.
  Future<int?> turn(Duration wait) async {
    final answer = await ServiceMailbox.call(
      _Op.turn,
      (arguments) => arguments
        ..u64(_handle)
        ..i64(wait.inMilliseconds),
    );
    if (answer.u8() != 0) return null;
    final received = answer.u32();
    answer.end();
    return received;
  }

  /// Waits until no group runs.
  Future<void> settled() => _call(op: _Op.settled, write: (_) {});

  /// Leaves the lane and drops the worker; does nothing the second time.
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _lane.leave();
    kitCall(op: _Op.dispose, write: (arguments) => arguments.u64(_handle)).end();
  }

  /// Calls [op] on this worker with what [write] adds, which answers
  /// nothing.
  Future<void> _call({required int op, required void Function(KitWriter arguments) write}) async {
    final answer = await ServiceMailbox.call(op, (arguments) {
      arguments.u64(_handle);
      write(arguments);
    });
    answer
      ..u8()
      ..end();
  }

  /// Runs the task [task] of the lane.
  Future<List<int>> _serve(ServiceTask task) async {
    final reader = KitReader(task.payload);
    final answer = KitWriter();
    switch (reader.u8()) {
      case 0:
        final max = reader.u32();
        final lease = Duration(milliseconds: reader.i64());
        final wait = Duration(milliseconds: reader.i64());
        final ids = await _host.receive(max, lease, wait, QueueWorkerLine._read(reader));
        answer.u32(ids.length);
        for (final id in ids) {
          answer.u32(id);
        }
      case 1:
        final id = reader.u32();
        final lease = Duration(milliseconds: reader.i64());
        await _host.extend(id: id, lease: lease, line: QueueWorkerLine._read(reader)!);
      case 2:
        final id = reader.u32();
        await _host.acknowledge(id: id, line: QueueWorkerLine._read(reader)!);
      case 3:
        final id = reader.u32();
        final isDead = reader.u8() == 0;
        await _host.publish(id: id, isDead: isDead, line: QueueWorkerLine._read(reader)!);
      case 4:
        final id = reader.u32();
        final attempt = reader.u32();
        final delay = Duration(milliseconds: reader.i64());
        await _host.park(id: id, attempt: attempt, delay: delay, line: QueueWorkerLine._read(reader)!);
      case 5:
        _host.log(QueueWorkerLine._read(reader)!);
      case 6:
        _host.forget(_ids(reader));
      case 7:
        for (final admission in await _host.admit(_ids(reader))) {
          final settlement = admission.settlement;
          if (settlement == null) {
            answer.u8(0);
            continue;
          }
          settlement._write(answer);
          if (settlement is QueueParked) answer.u8(admission.isHoldingQueue ? 1 : 0);
        }
      case 8:
        final slot = reader.u64();
        final settlements = await _run(task: task, slot: slot, ids: _ids(reader));
        if (settlements == null) {
          answer.u8(0);
        } else {
          answer.u8(1);
          for (final settlement in settlements) {
            settlement._write(answer);
          }
        }
      case 9:
        reader.u64();
        final timedOut = TimeoutException('Future not completed', _timeout);
        for (final settlement in _host.failed(ids: _ids(reader), error: timedOut, stackTrace: StackTrace.current)) {
          settlement._write(answer);
        }
    }
    return answer.finish();
  }

  /// Runs the handler on [ids] in [slot], and answers null once it
  /// returned, or how each ends once it threw; tells the engine when a
  /// handler it took back past its timeout ends.
  ///
  /// The engine takes the task back at the timeout, while the handler goes
  /// on: once both happened, in either order, the slot is counted as
  /// ended, exactly once. What a handler throws after its timeout is
  /// dropped, as the engine settled its messages already.
  Future<List<QueueSettlement>?> _run({required ServiceTask task, required int slot, required List<int> ids}) async {
    var isDone = false;
    void ended() {
      if (_isDisposed) return;
      kitCall(
        op: _Op.ended,
        write: (arguments) => arguments
          ..u64(_handle)
          ..u64(slot),
      ).end();
    }

    unawaited(
      task.cancelled.then((_) {
        if (isDone) ended();
      }),
    );
    try {
      await _host.run(ids);
      return null;
    } on Object catch (error, stackTrace) {
      if (task.isCancelled) return null;
      return _host.failed(ids: ids, error: error, stackTrace: stackTrace);
    } finally {
      isDone = true;
      if (task.isCancelled) ended();
    }
  }

  /// The `u32` count of `u32` numbers [reader] holds next.
  static List<int> _ids(KitReader reader) => [for (var left = reader.u32(); left > 0; left--) reader.u32()];
}
