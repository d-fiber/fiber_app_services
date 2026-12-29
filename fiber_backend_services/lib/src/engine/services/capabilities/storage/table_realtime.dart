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

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';
import 'package:fiber_backend_services/src/engine/services/call/mailbox.dart';

abstract final class _Op {
  /// `TABLE_REALTIME_INITIALIZE`.
  static const int initialize = 0x20A0;

  /// `TABLE_REALTIME_ANNOUNCE`.
  static const int announce = 0x20A1;

  /// `TABLE_REALTIME_VIEW`.
  static const int view = 0x20A2;

  /// `TABLE_REALTIME_VIEWED`.
  static const int viewed = 0x20A3;

  /// `TABLE_REALTIME_RELEASE`.
  static const int release = 0x20A4;
}

/// How a line of the realtime of a table is written.
enum TableRealtimeLevel {
  /// Something worth knowing.
  info,

  /// Something that went wrong, which the realtime went on without.
  warning,

  /// Something that went wrong for good.
  error,
}

/// A line the realtime of a table asks its host to write, such as an event
/// the bus never took.
final class TableRealtimeLine {
  /// The scope of the logger, `realtime`.
  final String scope;

  /// How it is written.
  final TableRealtimeLevel level;

  /// What happened.
  final String message;

  /// What it carries, in order.
  final Map<String, Object?> fields;

  /// The line [message] of [scope] as [level], carrying [fields].
  const TableRealtimeLine({required this.scope, required this.level, required this.message, required this.fields});
}

/// Where the changes of a table go out: the bus of the host, its log and
/// its metrics.
///
/// Each method runs in the zone of the announcement it serves.
abstract interface class TableRealtimeHost {
  /// Publishes [payload] on the topic [name], narrowed to [key] when given.
  ///
  /// What it throws is the reason the event is tried again, then logged.
  Future<void> publish({required String name, required String? key, required String payload});

  /// Writes [line].
  void log(TableRealtimeLine line);

  /// Counts an event that went out [seconds] after the start of the
  /// transaction of its change.
  void delayed(double seconds);

  /// Counts an event the bus never took.
  void lost();
}

/// The settings of the realtime of a table.
final class TableRealtimeSettings {
  /// The name of the topics, such as `todos`.
  final String name;

  /// The column, as `toJson` names it, whose value keys the topics of a
  /// row.
  final String key;

  /// The columns of the primary key, as `toJson` names them.
  final List<String> primaryKey;

  /// Whether every change also goes out on the topic [name] itself.
  final bool isWholeTable;

  /// Whether each follower reads the row again under its own rights.
  final bool isPerCaller;

  /// The waits before each new try of an event the bus did not take.
  final List<Duration> retryWaits;

  /// The topics named [name], keyed by the column [key], of the rows
  /// identified by [primaryKey], sent on the whole topic too when
  /// [isWholeTable], read again for each follower when [isPerCaller], an
  /// event the bus refuses tried again after each of [retryWaits].
  const TableRealtimeSettings({
    required this.name,
    required this.key,
    required this.primaryKey,
    required this.isWholeTable,
    required this.isPerCaller,
    required this.retryWaits,
  });
}

/// What happened to a row.
enum TableChangeKind {
  /// It was inserted.
  created,

  /// It was updated.
  updated,

  /// It was deleted.
  deleted,
}

/// What a follower sees of an event, as [TableRealtimeHandle.view] and
/// [TableRealtimeHandle.viewed] answer it.
sealed class TableRealtimeView {
  const TableRealtimeView();
}

/// The event is not a change of the table: the caller logs and drops it.
final class TableRealtimeDropped extends TableRealtimeView {
  /// The event dropped.
  const TableRealtimeDropped();
}

/// The event goes to the follower as it was published.
final class TableRealtimeSame extends TableRealtimeView {
  /// The event as it is.
  const TableRealtimeSame();
}

/// The follower receives [data] instead.
final class TableRealtimeEvent extends TableRealtimeView {
  /// The event, encoded as JSON.
  final String data;

  /// The event [data].
  const TableRealtimeEvent(this.data);
}

/// The row of the primary key [key] is read again for the follower first,
/// then [TableRealtimeHandle.viewed] says what it sees.
final class TableRealtimeRead extends TableRealtimeView {
  /// Each column of the primary key with its value, as `jsonDecode` reads
  /// it from the event.
  final Map<String, Object?> key;

  /// The read of [key].
  const TableRealtimeRead(this.key);
}

/// Nothing goes to the follower.
final class TableRealtimeNothing extends TableRealtimeView {
  /// No event.
  const TableRealtimeNothing();
}

/// The realtime of a table, run by the engine: which topics a change of a
/// row goes out on and with what event, what a follower of a topic sees of
/// an event, and the publication that tries an event again when the bus
/// does not take it.
///
/// The engine asks the [TableRealtimeHost] given at
/// [TableRealtimeHandle.initialize] through the tasks of a lane, served while an
/// announcement is in flight. A view answers at once, in the turn of its
/// caller.
///
/// ```dart
/// final realtime = await TableRealtimeHandle.initialize(settings, host);
/// await realtime.announce(id: 812, kind: TableChangeKind.created, at: at, row: '{"id":"7"}');
/// final view = realtime.view(event.data, isNarrowed: false);
/// ```
final class TableRealtimeHandle {
  /// Lets go of the realtime of a handle nobody holds any more.
  static final Finalizer<int> _released = Finalizer(_release);

  /// The handle in the engine.
  final int _handle;

  /// The lane of its tasks.
  final int _lane;

  /// Where the changes go out.
  final TableRealtimeHost _host;

  /// The lane served while announcements are in flight.
  ServiceLane? _served;

  /// The zone each announcement in flight started in, by number.
  final Map<int, Zone> _calls = {};

  /// The number of the next announcement.
  int _next = 0;

  TableRealtimeHandle._({required this._handle, required this._lane, required this._host});

  /// The realtime of a table of [settings], served by [host], ready.
  static Future<TableRealtimeHandle> initialize(TableRealtimeSettings settings, TableRealtimeHost host) async {
    final initialized = kitCall(
      op: _Op.initialize,
      write: (arguments) {
        arguments
          ..text(settings.name)
          ..text(settings.key)
          ..u32(settings.primaryKey.length);
        for (final column in settings.primaryKey) {
          arguments.text(column);
        }
        arguments
          ..u8(settings.isWholeTable ? 1 : 0)
          ..u8(settings.isPerCaller ? 1 : 0)
          ..u32(settings.retryWaits.length);
        for (final wait in settings.retryWaits) {
          arguments.u64(wait.inMicroseconds);
        }
      },
    );
    final handle = initialized.u64();
    final lane = initialized.u32();
    initialized.end();
    final realtime = TableRealtimeHandle._(handle: handle, lane: lane, host: host);
    _released.attach(realtime, handle, detach: realtime);
    return realtime;
  }

  /// Announces the change [id] of [kind], whose transaction started at
  /// [at], to [row] from [before], each the `jsonEncode` of a `toJson`:
  /// writes the lines of the values no topic key holds, publishes the event
  /// on each topic and counts it sent or lost. It never throws.
  Future<void> announce({
    required int id,
    required TableChangeKind kind,
    required DateTime at,
    required String row,
    String? before,
  }) async {
    final number = ++_next;
    _calls[number] = Zone.current;
    _served ??= ServiceMailbox.serve(_lane, _task);
    try {
      final answer = await ServiceMailbox.call(
        _Op.announce,
        (arguments) => arguments
          ..u64(_handle)
          ..u32(number)
          ..i64(id)
          ..u8(kind.index)
          ..i64(at.microsecondsSinceEpoch)
          ..text(row)
          ..optionalText(before),
      );
      answer
        ..u8()
        ..end();
    } finally {
      _calls.remove(number);
      if (_calls.isEmpty) {
        _served?.leave();
        _served = null;
      }
    }
  }

  /// What a follower sees of the event [data] on a topic whose condition
  /// holds when [isNarrowed], before any read.
  ///
  /// Throws a [JsonUnsupportedObjectError] when the event holds a number
  /// too large for a double, which `jsonEncode` refuses to write again.
  TableRealtimeView view(String data, {required bool isNarrowed}) => _answer(
    kitCall(
      op: _Op.view,
      write: (arguments) => arguments
        ..u64(_handle)
        ..text(data)
        ..u8(isNarrowed ? 1 : 0),
    ),
  );

  /// What a follower sees of the event [data] once its row was read again
  /// as [row], the `jsonEncode` of its `toJson`, or none was, on a topic
  /// whose condition reads [columns], or more than columns when null.
  ///
  /// Throws as [view] does.
  TableRealtimeView viewed(String data, {required String? row, required List<String>? columns}) {
    final answer = kitCall(
      op: _Op.viewed,
      write: (arguments) {
        arguments
          ..u64(_handle)
          ..text(data)
          ..optionalText(row)
          ..u8(columns == null ? 0 : 1)
          ..u32(columns?.length ?? 0);
        for (final column in columns ?? const <String>[]) {
          arguments.text(column);
        }
      },
    );
    return _answer(answer);
  }

  /// Drops the realtime in the engine; the handle is of no use after.
  void release() {
    _released.detach(this);
    _release(_handle);
  }

  static void _release(int handle) => kitCall(op: _Op.release, write: (arguments) => arguments.u64(handle)).end();

  static TableRealtimeView _answer(KitReader answer) {
    final TableRealtimeView view;
    switch (answer.u8()) {
      case 0:
        view = const TableRealtimeDropped();
      case 1:
        view = const TableRealtimeSame();
      case 2:
        view = TableRealtimeEvent(answer.text());
      case 3:
        view = TableRealtimeRead({
          for (var left = answer.u32(); left > 0; left--) answer.text(): jsonDecode(answer.text()),
        });
      case 4:
        view = const TableRealtimeNothing();
      default:
        final infinite = answer.f64();
        answer.end();
        throw JsonUnsupportedObjectError(infinite);
    }
    answer.end();
    return view;
  }

  Future<List<int>> _task(ServiceTask task) {
    final reader = KitReader(task.payload);
    final kind = reader.u8();
    final number = reader.u32();
    final zone = _calls[number];
    if (zone == null) return Future.value(_failed(StateError('The announcement $number ended.')));
    return zone.run(() => _serveTask(kind: kind, reader: reader));
  }

  Future<List<int>> _serveTask({required int kind, required KitReader reader}) async {
    final answer = KitWriter()..u8(0);
    switch (kind) {
      case 0:
        try {
          await _host.publish(name: reader.text(), key: reader.optionalText(), payload: reader.text());
        } on Object catch (error) {
          return _failed(error);
        }
      case 1:
        _host.log(_line(reader));
      case 2:
        _host.delayed(reader.f64());
      default:
        _host.lost();
    }
    return answer.finish();
  }

  /// The answer of a publication that threw [error].
  static List<int> _failed(Object error) =>
      (KitWriter()
            ..u8(1)
            ..text('$error'))
          .finish();

  /// The line [reader] holds.
  static TableRealtimeLine _line(KitReader reader) {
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
    return TableRealtimeLine(
      scope: scope,
      level: TableRealtimeLevel.values[level - 1],
      message: message,
      fields: fields,
    );
  }
}
