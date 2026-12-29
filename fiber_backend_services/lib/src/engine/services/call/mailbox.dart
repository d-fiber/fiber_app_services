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
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';
import 'package:fiber_backend_services/src/engine/native.dart';
import 'package:fiber_backend_services/src/engine/wire.dart';

/// The mailbox of this isolate, through which the services of
/// `fiber_scribe_core/services` answer the calls that wait on the network.
///
/// A command to Valkey takes a round trip, which the isolate spends
/// serving other requests: the call runs as a task in Rust, and its answer
/// comes back through this mailbox, which the engine wakes once for all the
/// answers that arrive before the isolate takes them. A subscription posts
/// each of its messages here too. No server is needed, so a test or a task
/// calls Valkey as a route does.
///
/// Each isolate has one, set up on its first call. It keeps the isolate
/// alive only while a call waits, so an isolate whose calls are all
/// answered can end. An isolate that ends with a call still running, a
/// subscription it never stopped, needs no [dispose]: the engine finds its
/// port gone and stops the calls itself.
///
/// The same mailbox runs the tasks the engine hands to the isolates, the
/// handlers of jobs for instance, once the isolate joined their lane with
/// [serve]; an isolate that ends with tasks in hand loses them to another
/// isolate of the lane.
///
/// ```dart
/// final answer = await ServiceMailbox.call(
///   0x1001,
///   (arguments) => arguments
///     ..u32(10)
///     ..bytes([1, 2]),
/// );
/// answer.bytes(); // [1, 2]
/// ```
abstract final class ServiceMailbox {
  /// The mailbox of this isolate, or null before its first use and after
  /// [dispose].
  static _Mailbox? _current;

  /// The mailbox of this isolate, set up on first use, or after [dispose].
  ///
  /// It is set up in the root zone, whichever zone first asks for it, such
  /// as the zone of a request whose handling ends long before the isolate:
  /// each call runs its events in the zone it was started in, never in the
  /// zone of another, and the tasks of a lane run in the root zone.
  static _Mailbox get _mailbox => _current ??= Zone.root.run<_Mailbox>(
    () => _Mailbox(engineReceivePort(onPost: _Mailbox._wake, name: 'engine services')),
  );

  /// Runs the operation [op] of the services, its arguments written by
  /// [write], and answers a reader on its answer once Rust gives it.
  ///
  /// Fails with a [KitFailure] when the services refuse the call.
  static Future<KitReader> call(int op, void Function(KitWriter arguments) write) =>
      _mailbox.call(op: op, write: write);

  /// Runs the operation [op] that streams, its arguments written by
  /// [write], handing each of its events to [onEvent].
  ///
  /// The stream goes on until its operation ends, which settles
  /// [ServiceStream.done], or until [ServiceStream.cancel].
  static ServiceStream stream(
    int op,
    void Function(KitWriter arguments) write,
    void Function(KitReader event) onEvent,
  ) => _mailbox.stream(op: op, write: write, onEvent: onEvent);

  /// Runs the tasks of [lane] the engine hands this isolate with
  /// [handler], until [ServiceLane.leave] or [dispose].
  ///
  /// Each task goes to the isolate of the lane with the fewest in hand.
  /// What [handler] answers settles the task; what it throws settles it as
  /// a failure, with the text of the error. A task the engine takes back,
  /// past its deadline or handed to another isolate, completes
  /// [ServiceTask.cancelled], and what its handler answers then is dropped.
  /// The isolate stays alive while it serves a lane.
  ///
  /// Fails with a [StateError] when this isolate already serves [lane].
  ///
  /// ```dart
  /// final lane = ServiceMailbox.serve(1, (task) => task.payload);
  /// lane.leave();
  /// ```
  static ServiceLane serve(int lane, FutureOr<List<int>> Function(ServiceTask task) handler) =>
      _mailbox.serve(lane: lane, handler: handler);

  /// Disposes of the mailbox of this isolate: its calls stop, and those
  /// still waiting fail with a [StateError]; it leaves every lane, and its
  /// tasks go to other isolates. The next call sets up another one; does
  /// nothing before the first.
  static void dispose() => _current?.dispose();
}

/// The mailbox of one isolate, behind [ServiceMailbox].
final class _Mailbox {
  /// The kind of the event that answers a call, after which it is over.
  static const int _answer = 1;

  /// The kind of an event of a call that streams.
  static const int _event = 2;

  /// The kind of the event that hands a task to this isolate.
  static const int _task = 3;

  /// The kind of the event that takes a task back from this isolate.
  static const int _taskCancel = 4;

  /// The port the engine wakes this isolate through.
  final RawReceivePort _port;

  /// The number the engine gave this mailbox.
  final int _number;

  /// The calls in flight, by the number this mailbox gave each.
  final Map<int, _Call> _calls = {};

  /// The handler of each lane this isolate joined, by lane.
  final Map<int, _Lane> _lanes = {};

  /// The tasks this isolate runs, by the number the engine gave each.
  final Map<int, _Task> _tasks = {};

  /// The number the next call gets.
  int _next = 1;

  /// Whether [dispose] ran.
  bool _isDisposed = false;

  /// The mailbox woken through [_port].
  _Mailbox(this._port) : _number = _servicesInitialize(enginePort(_port)) {
    _port.keepIsolateAlive = false;
  }

  /// Runs the operation [op], as [ServiceMailbox.call] says; fails with a
  /// [StateError] once disposed of.
  Future<KitReader> call({required int op, required void Function(KitWriter arguments) write}) =>
      _start(op: op, write: write, onEvent: null).done;

  /// Runs the operation [op] that streams, as [ServiceMailbox.stream] says.
  ServiceStream stream({
    required int op,
    required void Function(KitWriter arguments) write,
    required void Function(KitReader event) onEvent,
  }) => _start(op: op, write: write, onEvent: onEvent);

  /// Runs the tasks of [lane] with [handler], as [ServiceMailbox.serve]
  /// says; fails with a [StateError] once disposed of.
  ServiceLane serve({required int lane, required FutureOr<List<int>> Function(ServiceTask task) handler}) {
    if (_isDisposed) throw StateError('The mailbox of the services is disposed of.');
    if (_lanes.containsKey(lane) || _tasksJoin(_number, lane) == 0) {
      throw StateError('This isolate already serves the lane $lane.');
    }
    final joined = _Lane(mailbox: this, lane: lane, handler: handler);
    _lanes[lane] = joined;
    _keepAlive();
    return joined;
  }

  /// Disposes of this mailbox, as [ServiceMailbox.dispose] says.
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    if (identical(ServiceMailbox._current, this)) ServiceMailbox._current = null;
    _servicesDispose(_number);
    _port.close();
    _lanes.clear();
    final tasks = _tasks.values.toList();
    _tasks.clear();
    for (final task in tasks) {
      task.cancel();
    }
    final calls = _calls.values.toList();
    _calls.clear();
    for (final call in calls) {
      call.fail(StateError('The mailbox of the services is disposed of.'));
    }
  }

  /// Leaves [lane]; the tasks of the lane this isolate holds are taken
  /// back and go to another isolate.
  void _leave(int lane) {
    if (_lanes.remove(lane) == null || _isDisposed) return;
    _tasksLeave(_number, lane);
    _keepAlive();
  }

  /// Keeps this isolate alive while a call waits or it serves a lane.
  void _keepAlive() => _port.keepIsolateAlive = _calls.isNotEmpty || _lanes.isNotEmpty;

  /// Submits the call of [op] with the arguments of [write], and keeps it
  /// until its answer, handing its events to [onEvent].
  ServiceStream _start({
    required int op,
    required void Function(KitWriter arguments) write,
    required void Function(KitReader event)? onEvent,
  }) {
    final number = _next++;
    final call = _Call(mailbox: this, number: number, onEvent: onEvent);
    if (_isDisposed) {
      call.fail(StateError('The mailbox of the services is disposed of.'));
      return call;
    }
    final arguments = KitWriter();
    write(arguments);
    final input = arguments.finish();
    if (_servicesSubmit(_number, number, op, input.address, input.length) == 0) {
      call.fail(StateError('The services refused the call $number.'));
      return call;
    }
    _calls[number] = call;
    _keepAlive();
    return call;
  }

  /// Stops the call [number], which gets no answer.
  void _cancel(int number) {
    if (_calls.remove(number) == null) return;
    _servicesCancel(_number, number);
    _keepAlive();
  }

  /// Takes every event waiting in the mailbox of this isolate, as the
  /// engine wakes it.
  static void _wake(Object? kind) => ServiceMailbox._current?._drain();

  /// Takes every event waiting and hands each to its call.
  void _drain() {
    final length = malloc<IntPtr>();
    try {
      final data = _servicesTake(_number, length);
      if (data == nullptr) return;
      final size = length.value;
      try {
        forEachEvent(batch: data.asTypedList(size), handle: _handle);
      } finally {
        engineFree(data, size);
      }
    } finally {
      malloc.free(length);
    }
  }

  /// Hands the event of [kind] with [bytes] to the call [id], dropping the
  /// event of a call no longer in flight, one cancelled.
  ///
  /// What a handler throws goes to the standard error, and the next event
  /// is handled all the same: the engine wakes this isolate outside any
  /// zone, where an uncaught error would end it.
  void _handle(int kind, int id, Uint8List bytes) {
    if (kind == _task) {
      _receiveTask(id: id, bytes: bytes);
      return;
    }
    if (kind == _taskCancel) {
      _tasks.remove(id)?.cancel();
      return;
    }
    final call = _calls[id];
    if (call == null) return;
    if (kind == _event) {
      try {
        call.receive(KitReader(Uint8List.fromList(bytes)));
      } on Object catch (error, stackTrace) {
        stderr.writeln('$error\n$stackTrace');
      }
    } else if (kind == _answer) {
      _calls.remove(id);
      _keepAlive();
      call.answer(bytes);
    }
  }

  /// Runs the task [id], handed in [bytes] as a `u32` lane, a `u32`
  /// attempt and its payload, with the handler of its lane, and settles it
  /// once the handler is done, unless the engine took it back meanwhile.
  ///
  /// A task of a lane this isolate just left is dropped: the engine took
  /// it back as the isolate left.
  void _receiveTask({required int id, required Uint8List bytes}) {
    final data = ByteData.sublistView(bytes);
    final lane = _lanes[data.getUint32(0, Endian.little)];
    if (lane == null) return;
    final task = _Task(
      attempt: data.getUint32(4, Endian.little),
      payload: Uint8List.fromList(Uint8List.sublistView(bytes, 8)),
    );
    _tasks[id] = task;
    Future<List<int>>.sync(() => lane.handler(task)).then(
      (answer) => _settle(id: id, task: task, status: 0, bytes: answer),
      onError: (Object error, StackTrace _) => _settle(id: id, task: task, status: 1, bytes: utf8.encode('$error')),
    );
  }

  /// Settles the task [id] with [status], 0 for an answer, then [bytes],
  /// unless it was taken back.
  void _settle({required int id, required _Task task, required int status, required List<int> bytes}) {
    if (!identical(_tasks[id], task)) return;
    _tasks.remove(id);
    final framed = Uint8List(bytes.length + 1)
      ..[0] = status
      ..setRange(1, bytes.length + 1, bytes);
    _tasksSettle(_number, id, framed.address, framed.length);
  }
}

/// A lane of tasks this isolate serves, until [leave].
abstract interface class ServiceLane {
  /// The number of the lane.
  int get lane;

  /// Stops serving the lane: the engine hands this isolate no more of its
  /// tasks, and takes back those it holds, which go to another isolate. A
  /// second call does nothing.
  void leave();
}

/// A task the engine handed to this isolate.
abstract interface class ServiceTask {
  /// The times the engine handed this task to an isolate, 1 the first
  /// time; more when an isolate that held it ended or left its lane, which
  /// may have run it in part.
  int get attempt;

  /// What the task carries, as the engine wrote it.
  Uint8List get payload;

  /// Completes once the engine took this task back, past its deadline or
  /// handed to another isolate; its answer is then dropped.
  Future<void> get cancelled;

  /// Whether the engine took this task back.
  bool get isCancelled;
}

/// A lane of a [ServiceMailbox].
final class _Lane implements ServiceLane {
  /// The mailbox serving the lane.
  final _Mailbox _mailbox;
  @override
  final int lane;

  /// What runs each task of the lane.
  final FutureOr<List<int>> Function(ServiceTask task) handler;

  /// The lane [lane] of [_mailbox], whose tasks [handler] runs.
  _Lane({required this._mailbox, required this.lane, required this.handler});

  @override
  void leave() {
    if (identical(_mailbox._lanes[lane], this)) _mailbox._leave(lane);
  }
}

/// A task a [ServiceMailbox] runs.
final class _Task implements ServiceTask {
  @override
  final int attempt;
  @override
  final Uint8List payload;

  /// What [cancelled] completes.
  final Completer<void> _cancelled = Completer();

  /// The task handed for the [attempt]th time with [payload].
  _Task({required this.attempt, required this.payload});

  @override
  Future<void> get cancelled => _cancelled.future;

  @override
  bool get isCancelled => _cancelled.isCompleted;

  /// Marks the task as taken back.
  void cancel() {
    if (!_cancelled.isCompleted) _cancelled.complete();
  }
}

/// A call that streams: its events go to the handler it was started with,
/// until its operation ends or it is cancelled.
abstract interface class ServiceStream {
  /// Completes with the answer of the operation once it ends on its own,
  /// and never once cancelled.
  Future<KitReader> get done;

  /// Stops the call: Rust drops its work where it waits, a connection it
  /// held closes, and no event follows. A second call does nothing.
  void cancel();
}

/// A call in flight of a [ServiceMailbox].
final class _Call implements ServiceStream {
  /// The mailbox of this call.
  final _Mailbox _mailbox;

  /// The number of this call in its mailbox.
  final int _number;

  /// What receives each event, or null for a call that answers once.
  final void Function(KitReader event)? _onEvent;

  /// What [done] answers.
  final Completer<KitReader> _answer = Completer();

  /// The call [_number] of [_mailbox], whose events go to [_onEvent].
  _Call({required this._mailbox, required this._number, required void Function(KitReader event)? onEvent})
    : _onEvent = onEvent == null ? null : Zone.current.bindUnaryCallbackGuarded(onEvent);

  @override
  Future<KitReader> get done => _answer.future;

  @override
  void cancel() => _mailbox._cancel(_number);

  /// Hands [event] to the handler of this call.
  void receive(KitReader event) => _onEvent?.call(event);

  /// Settles [done] with the framed outcome in [framed]: a status byte, 0
  /// then the answer, or the kind of a failure then its message.
  void answer(Uint8List framed) {
    final status = framed.isEmpty ? KitFailureKind.internal.index + 1 : framed[0];
    final rest = Uint8List.fromList(Uint8List.sublistView(framed, 1));
    if (status == 0) {
      _answer.complete(KitReader(rest));
    } else {
      _answer.completeError(
        KitFailure(
          kind: KitFailureKind.values[(status - 1).clamp(0, 2)],
          message: utf8.decode(rest, allowMalformed: true),
        ),
      );
    }
  }

  /// Fails [done] with [error].
  void fail(Object error) {
    if (!_answer.isCompleted) _answer.completeError(error);
  }
}

/// Sets up a mailbox woken through the native port [port]; gives its number.
@Native<Uint64 Function(Int64)>(
  symbol: 'engine_services_initialize',
  assetId: 'package:fiber_backend_services/src/engine/native.dart',
)
external int _servicesInitialize(int port);

/// Starts the operation [op] on [length] bytes at [data] as the call
/// [call] of [mailbox]; 1 when it started.
///
/// It is declared here, beside its one caller, since a leaf call that
/// passes `Uint8List.address` gets a trampoline in the library that
/// declares it (`call.dart` says why).
@Native<Uint8 Function(Uint64, Uint64, Uint32, Pointer<Uint8>, IntPtr)>(
  symbol: 'engine_services_submit',
  assetId: 'package:fiber_backend_services/src/engine/native.dart',
  isLeaf: true,
)
external int _servicesSubmit(
  int mailbox,
  int call,
  int op,
  Pointer<Uint8> data,
  int length,
);

/// Takes every event waiting in [mailbox], its length in [length].
@Native<Pointer<Uint8> Function(Uint64, Pointer<IntPtr>)>(
  symbol: 'engine_services_take',
  assetId: 'package:fiber_backend_services/src/engine/native.dart',
  isLeaf: true,
)
external Pointer<Uint8> _servicesTake(int mailbox, Pointer<IntPtr> length);

/// Stops the call [call] of [mailbox]; 1 when it was in flight.
@Native<Uint8 Function(Uint64, Uint64)>(
  symbol: 'engine_services_cancel',
  assetId: 'package:fiber_backend_services/src/engine/native.dart',
  isLeaf: true,
)
external int _servicesCancel(int mailbox, int call);

/// Disposes of [mailbox]; 1 when it was set up. It waits for a wake under
/// way, so it is no leaf call.
@Native<Uint8 Function(Uint64)>(
  symbol: 'engine_services_dispose',
  assetId: 'package:fiber_backend_services/src/engine/native.dart',
)
external int _servicesDispose(int mailbox);

/// Adds the isolate of [mailbox] to the lane [lane] of the tasks; 1 when
/// it joined. It may post the tasks waiting on the lane, so it is no leaf
/// call.
@Native<Uint8 Function(Uint64, Uint32)>(
  symbol: 'engine_tasks_join',
  assetId: 'package:fiber_backend_services/src/engine/native.dart',
)
external int _tasksJoin(int mailbox, int lane);

/// Removes the isolate of [mailbox] from the lane [lane]; 1 when it was on
/// it. It posts the tasks it held to other isolates, so it is no leaf call.
@Native<Uint8 Function(Uint64, Uint32)>(
  symbol: 'engine_tasks_leave',
  assetId: 'package:fiber_backend_services/src/engine/native.dart',
)
external int _tasksLeave(int mailbox, int lane);

/// Settles the task [task] of [mailbox] with the [length] framed bytes at
/// [data]; 1 when the settle was taken.
@Native<Uint8 Function(Uint64, Uint64, Pointer<Uint8>, IntPtr)>(
  symbol: 'engine_tasks_settle',
  assetId: 'package:fiber_backend_services/src/engine/native.dart',
  isLeaf: true,
)
external int _tasksSettle(int mailbox, int task, Pointer<Uint8> data, int length);
