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

/// The realtime of a table: each change of its rows sent to the clients
/// that follow it.
library;

import 'dart:async';
import 'dart:convert';

import 'package:fiber_backend_services/src/database/reaction/reactions.dart';
import 'package:fiber_backend_services/src/database/reaction/row_change.dart';
import 'package:fiber_backend_services/src/database/realtime/caller_reads.dart';
import 'package:fiber_backend_services/src/database/realtime/table_topic.dart';
import 'package:fiber_backend_services/src/database/table/condition/condition.dart';
import 'package:fiber_backend_services/src/database/table/field/field.dart';
import 'package:fiber_backend_services/src/diagnostics/logging/logger.dart';
import 'package:fiber_backend_services/src/diagnostics/metrics/metrics.dart';
import 'package:fiber_backend_services/src/engine/services.dart'
    show
        TableChangeKind,
        TableRealtimeDropped,
        TableRealtimeEvent,
        TableRealtimeHandle,
        TableRealtimeHost,
        TableRealtimeLevel,
        TableRealtimeLine,
        TableRealtimeNothing,
        TableRealtimeRead,
        TableRealtimeSame,
        TableRealtimeSettings;
import 'package:fiber_backend_services/src/realtime/realtime_bus.dart';
import 'package:fiber_backend_services/src/realtime/realtime_event.dart';
import 'package:fiber_backend_services/src/realtime/topic.dart';
import 'package:fiber_backend_services/src/types/errors/programming_error.dart';
import 'package:fiber_backend_services/src/types/models/json_model.dart';
import 'package:fiber_backend_services/src/types/scope/caller.dart';
import 'package:fiber_observable/fiber_observable.dart' show NotInitializedError, Observable, ObservableBoolean;
import 'package:meta/meta.dart';

/// The logger of the realtime of the tables, whose lines carry the scope
/// `realtime`.
const Logger _log = Logger('realtime');

/// The changes of the table named [name] in its topics, sent to every
/// client that follows one, on any instance.
///
/// A route that publishes by hand after each write forgets the writes made
/// elsewhere, by a webhook, a cron or `unscopedSql`, and announces a write
/// whose transaction then rolls back. A table declared `..realtime()` is
/// announced from the outbox of its reactions instead: Postgres captures
/// each change in the transaction of its write, and the delivery hands it
/// here once it commits, whatever code made it, so a committed write is
/// never missed and a rolled back one is never seen.
///
/// Each change is one event, `{"change": 812, "kind": "updated",
/// "primaryKey": {"id": "..."}, "row": {...}}`: the number of the change,
/// `created`, `updated` or `deleted`, the key of the row, and the row as
/// `toJson` writes it, after a deletion the row as it was, the secret
/// columns left out. An event over `RealtimeBus.maxEventBytes` with its row
/// goes without it, and the client reads the row from a route. The
/// delivery may hand a change twice and out of order, so a client keeps,
/// for each row, the event of the highest change, and ignores one below
/// it.
///
/// A table [isPerCaller], one with an owner, groups, access rules or columns
/// only some callers read, sends no row through Valkey: its event carries
/// the number, the kind and the key, and each instance reads the row again
/// under the rights of each caller that follows it ([CallerReads]), as
/// that caller's own request would, at the moment of the event. A caller
/// receives the row as it reads it, its columns limited to some callers
/// filled only when it is one of them; an update of a row it no longer
/// reads, moved to another owner or another key, comes as `left`, with
/// the key alone; a creation it cannot read comes as nothing; a deletion
/// comes with the key alone, since the row is gone. The right to follow
/// the topic itself stays the `Subscription`'s to check.
///
/// The topics are [name] itself when [isWholeTable], and `<name>:<value>`
/// for the value of the column [key] of the row: an update that moves the
/// row from one value to another is sent on both, so the followers of the
/// old value see it leave. A row whose [key] is null, or whose value no
/// topic key can hold, is sent on [name] alone, or nowhere. An event that
/// Valkey does not take is tried again after each of [retryWaits], a
/// little over a second in all, then written to the log as an error,
/// counted in `scribe_realtime_events_lost_total` and dropped. It is not
/// handed back to the outbox: tried again ten seconds later, it would
/// reach a client that read the row from a route since, with no change
/// number to tell the older from the newer. When the subscription of an
/// instance breaks, its sockets close with 4503 and their clients read the
/// state again. The time from the start of the transaction of a change to
/// its event is `scribe_realtime_event_delay_seconds`.
///
/// A change that no reaction of the project waits for is captured only
/// while some client follows a topic of the table, so a table nobody
/// follows costs its writes nothing: a socket that follows one of its
/// topics waits, before it opens, for the capture to copy every change
/// ([follow]), and the capture stops two minutes after the last follower
/// left.
///
/// A [TableRealtime] is a declaration: it acquires nothing when it is
/// created, so the generator writes it as a top-level `final`. The
/// realtime of each table in the engine is state of the process, which
/// [initialize] starts for every realtime the project declares and
/// [dispose] lets go of; `Services.initialize()` and `Services.dispose()`
/// run them, from the `realtimes` of the generated `ProjectCapabilities`.
/// A change announced or an event viewed before [initialize] throws a
/// [NotInitializedError].
///
/// The generator of `scribe_cli` writes one for each table declared
/// `..realtime()`, passes [announce] to its `TableClient`, lists it in the
/// `realtimes` of `ProjectCapabilities`, and gives the table `topic` and
/// `events`, which a `Subscription` returns and a test listens to:
///
/// ```dart
/// final todoRealtime = TableRealtime<Todo, TodoWhere>(
///   name: 'todos',
///   table: 'todos',
///   key: 'id',
///   primaryKey: const ['id'],
///   read: (filter) => todoTable.where(filter).one(),
///   isWholeTable: true,
/// );
///
/// // in a Subscription
/// List<Topic> send(SendContext context) =>
///     [Database.todos.topic(TodoId(context.param('id')))];
/// ```
final class TableRealtime<T extends JsonModel, W extends Where<W>> {
  /// The name of the topics of the table, such as `todos`: the function
  /// that declares it, in kebab case.
  final String name;

  /// The name of the table in Postgres, such as `todos`, whose capture
  /// [follow] keeps on.
  final String table;

  /// The column, as `toJson` names it, whose value keys the topics of a
  /// row, such as `id` or `todo_id`.
  final String key;

  /// The columns of the key of the table, as `toJson` names them, which
  /// each event carries.
  final List<String> primaryKey;

  /// Whether every change is also sent on the topic [name] itself, for a
  /// table whose rows every caller reads.
  final bool isWholeTable;

  /// Whether the rows of the table are read again under the rights of each
  /// follower, for a table whose rows not every caller reads.
  final bool isPerCaller;

  /// The read of the row the conditions of a filter keep, under the rights
  /// of the current request: the `where(...).one()` of the table.
  final Future<T?> Function(Filter<W> filter) read;

  /// What gives a fresh [W] of the table to write a condition on, its
  /// `Where` constructor.
  final W Function() columns;

  /// How long the events of the table are kept, so that a client that
  /// connects again receives the changes it missed rather than reading
  /// the state again; null to keep none.
  ///
  /// A change made while no instance followed the table was not captured,
  /// so the first follow after such a time marks a gap, and a replay from
  /// before it tells its client to read the state again.
  final Duration? replay;

  /// The event each caller key sees of an event of the bus, shared by the
  /// sockets of one caller.
  final Expando<Map<String, Future<RealtimeEvent?>>> _seen = Expando();

  /// The realtime of each table in the engine, by the name of its topics,
  /// from [initialize] until [dispose].
  static final Map<String, TableRealtimeHandle> _handles = {};

  /// Whether [initialize] completed and [dispose] has not run since.
  static final ObservableBoolean _isInitialized = ObservableBoolean();

  /// The waits before each new try of an event Valkey did not take: 50,
  /// 200 and 800 milliseconds, a little over a second in all.
  ///
  /// A blip of Valkey, a failover or a full connection, passes in that
  /// time, and an event a second late is still one the client orders by
  /// its change number; longer, the delivery would hold every other change
  /// of its batch back.
  static const List<Duration> retryWaits = [
    Duration(milliseconds: 50),
    Duration(milliseconds: 200),
    Duration(milliseconds: 800),
  ];

  /// The realtime of the Postgres table [table] whose topics are named
  /// [name], keyed by the column [key], whose rows are identified by the
  /// columns [primaryKey] and read again by [read].
  ///
  /// It makes [follow] what a socket following one of its topics waits for
  /// before it opens (`RealtimeBus.prepareWith`), and, when [isPerCaller],
  /// the read of the row under the rights of each follower how a socket
  /// shows its events (`RealtimeBus.viewWith`).
  ///
  /// Throws an [ArgumentError] when [name] is not lower-case letters,
  /// digits and dashes, up to 64 characters.
  TableRealtime({
    required this.name,
    required this.table,
    required this.key,
    required this.primaryKey,
    required this.read,
    required this.columns,
    this.isWholeTable = false,
    this.isPerCaller = false,
    this.replay,
  }) {
    Topic.checkName(name);
    RealtimeBus.prepareWith(name, follow);
    RealtimeBus.viewWith(name: name, view: view);
    if (replay case final keep?) RealtimeBus.keepFor(name: name, keep: keep);
  }

  /// The settings of the realtime of this table in the engine.
  TableRealtimeSettings get _settings => TableRealtimeSettings(
    name: name,
    key: key,
    primaryKey: primaryKey,
    isWholeTable: isWholeTable,
    isPerCaller: isPerCaller,
    retryWaits: retryWaits,
  );

  /// Whether the realtimes of the tables are initialized, now and as it
  /// changes.
  static Observable<bool> get isInitialized => _isInitialized.observable();

  /// How many realtimes [initialize] started and [dispose] has not let go
  /// of.
  static int get initializedCount => _handles.length;

  /// Starts the realtime of each table of [realtimes] in the engine, which
  /// decides the topics and the event of a change and what each follower
  /// sees of it, after letting go of those of a previous call.
  ///
  /// `Services.initialize()` calls it with the `realtimes` of the project;
  /// a test that announces through a realtime of its own calls it with it.
  ///
  /// Throws a [DuplicateDeclarationError] when two realtimes share a name.
  static Future<void> initialize(List<TableRealtime<JsonModel, Where<Object?>>> realtimes) async {
    final names = <String>[];
    for (final realtime in realtimes) {
      if (names.contains(realtime.name)) throw DuplicateDeclarationError(kind: 'realtime', name: realtime.name);
      names.add(realtime.name);
    }
    final handles = <String, TableRealtimeHandle>{
      for (final realtime in realtimes)
        realtime.name: await TableRealtimeHandle.initialize(realtime._settings, _Host(realtime.name)),
    };
    dispose();
    _handles.addAll(handles);
    _isInitialized.set(true);
  }

  /// Lets go of the realtime of every table; does nothing before
  /// [initialize].
  ///
  /// An announcement in flight ends first, since it holds its realtime;
  /// the engine frees each one once nothing holds it.
  static void dispose() {
    _handles.clear();
    _isInitialized.set(false);
  }

  /// The realtime of this table in the engine.
  ///
  /// Throws a [NotInitializedError] before [initialize], or when this
  /// table was not among its realtimes.
  TableRealtimeHandle get _engine =>
      _handles[name] ??
      (throw NotInitializedError(
        name: 'TableRealtime',
        remedy: 'await Services.initialize() first, or in a test await TableRealtime.initialize([$name])',
      ));

  /// The topic of every change of the table, or of those whose [key] holds
  /// [value] when given, such as `todos:7` for the value `7`.
  ///
  /// Throws an [ArgumentError] without [value] when the table is not sent
  /// whole, and when [value] is not letters, digits, `_`, `.`, `@` and `-`,
  /// up to 128 characters.
  ///
  /// The topic is a [TableTopic], which [TableTopic.where] narrows to the
  /// rows of a condition.
  TableTopic<W> topic([Object? value]) {
    if (value != null) return TableTopic(name: name, key: '$value', columns: columns);
    if (!isWholeTable) {
      throw ArgumentError.value(
        name,
        'value',
        'The changes of $name are sent by its $key alone',
      );
    }
    return TableTopic(name: name, key: null, columns: columns);
  }

  /// The events of the [topic] of [value], once every change of the table
  /// is captured, each with its data encoded as JSON; for a test that
  /// checks what a write announced.
  ///
  /// The future completes once the table is followed, as a socket opens
  /// only then, so a write made after it is announced.
  ///
  /// ```dart
  /// final announced = (await Database.todos.events(todo.id)).first;
  /// ```
  Future<Stream<RealtimeEvent>> events([Object? value]) async {
    final followed = RealtimeBus.current.events([topic(value)]);
    await follow();
    return followed;
  }

  /// The events of the [topic] of [value] as a socket of [caller] receives
  /// them, once every change of the table is captured; for a test that
  /// checks what a caller sees.
  ///
  /// ```dart
  /// final seen = (await todoRealtime.eventsSeenBy(caller: bob, value: todo.id)).first;
  /// ```
  Future<Stream<RealtimeEvent>> eventsSeenBy({required Caller caller, Object? value}) async {
    final followed = topic(value);
    final events = await this.events(value);
    return events
        .asyncMap((event) => view(event, caller, followed))
        .where((event) => event != null)
        .cast<RealtimeEvent>();
  }

  /// The event [caller] sees of [event], on its [topic]; null to send
  /// nothing.
  ///
  /// On a topic narrowed by [TableTopic.where], or on a table [isPerCaller],
  /// the row is read again, under the rights of [caller] for the latter,
  /// with the condition of the topic: a row read arrives with its kind and
  /// as [caller] reads it, an update of a row no longer read as `left` with
  /// the key alone, a creation not read as nothing, and a deletion with the
  /// key alone, and with the row as it was on a table every caller reads.
  /// An update of a table every caller reads whose columns read by the
  /// condition did not change is not told to a topic whose condition the
  /// row does not meet, since the row was not on it before either. On a
  /// topic of a table every caller reads without a condition, the event
  /// goes as it was published, without the row before.
  ///
  /// The views of one event are shared by the sockets of one caller key
  /// and one condition, and the reads of one event run together in one
  /// transaction ([CallerReads]). An event that is not one this table
  /// published, which only whoever can publish on Valkey could send, is
  /// logged and dropped.
  ///
  /// Throws what Postgres throws when the row cannot be read.
  @internal
  Future<RealtimeEvent?> view(
    RealtimeEvent event,
    Caller caller,
    Topic topic,
  ) {
    final filter = topic is TableTopic<W> ? topic.filter : null;
    final conditions = filter == null ? const <Condition>[] : filter(columns()).conditions;
    final seen = _seen[event] ??= {};
    final reader = isPerCaller ? CallerReads.keyOf(caller) : '*';
    return seen['$reader ${_conditionKey(conditions)}'] ??= _viewFor(
      event: event,
      caller: caller,
      filter: filter,
      conditions: conditions,
    );
  }

  /// The event [caller] sees of [event] through [filter], whose conditions
  /// are [conditions], read for it.
  Future<RealtimeEvent?> _viewFor({
    required RealtimeEvent event,
    required Caller caller,
    required Filter<W>? filter,
    required List<Condition> conditions,
  }) async {
    final engine = _engine;
    switch (engine.view(event.data, isNarrowed: conditions.isNotEmpty)) {
      case TableRealtimeDropped():
        _log.warning(
          message: 'event dropped, it is not a change of the table',
          fields: {'topic': event.topicId},
        );
        return null;
      case TableRealtimeSame():
        return event;
      case TableRealtimeEvent(:final data):
        return RealtimeEvent(topicId: event.topicId, data: data);
      case TableRealtimeRead(:final key):
        final read = await CallerReads.read(
          caller: isPerCaller ? caller : Caller.anonymous,
          read: () => this.read((o) => _matchingKey(o: filter?.call(o) ?? o, key: key)),
        );
        final view = engine.viewed(
          event.data,
          row: read == null ? null : jsonEncode(read.toJson()),
          columns: read != null || isPerCaller ? const [] : columnsRead(Conjunction(conditions))?.toList(),
        );
        return view is TableRealtimeEvent ? RealtimeEvent(topicId: event.topicId, data: view.data) : null;
      case TableRealtimeNothing():
        return null;
    }
  }

  /// The text and the values of [conditions] as SQL, which tells two
  /// topics of one condition apart from two of another.
  static String _conditionKey(List<Condition> conditions) {
    if (conditions.isEmpty) return '';
    final compiled = compileCondition(Conjunction(conditions));
    return '${compiled.sql} ${compiled.parameters}';
  }

  /// [o] narrowed to the row whose primary key is [key], as an event
  /// carries it.
  W _matchingKey({required W o, required Map<String, Object?> key}) {
    for (final column in primaryKey) {
      o.addCondition(
        Comparison(column: column, comparator: ComparisonOperator.equal, value: key[column]),
      );
    }
    return o;
  }

  /// Makes the capture of the table copy every change from the moment the
  /// returned future completes, and keeps it so while a client of this
  /// instance follows one of its topics.
  ///
  /// A socket that follows a topic of the table awaits it before its
  /// `open` frame. When the capture could not be kept on, the sockets of
  /// the table close with 4503, and their clients follow it again.
  ///
  /// Throws what Postgres throws when the follow cannot be recorded.
  ///
  /// When no instance followed the table until now, and its events are kept
  /// for a [replay], it marks a gap among them, since the changes of that
  /// time were never captured.
  Future<void> follow() async {
    final isWhole = await Reactions.follow(
      table,
      stillFollowed: () => RealtimeBus.current.follows(name),
      onLapse: () => RealtimeBus.current.endFollowersOf(name),
    );
    if (!isWhole) await RealtimeBus.current.markGap(name);
  }

  /// Sends [change] on the topics of its row, the row before it as well
  /// for an update.
  ///
  /// The generated `TableClient` runs it as the follower of its table, from
  /// the delivery of its reactions. It never throws: an event Valkey does
  /// not take after [retryWaits] is logged, counted and dropped.
  Future<void> announce(RowChange<T> change) async {
    final TableChangeKind kind;
    final T row;
    T? before;
    switch (change) {
      case CreatedRow(row: final created):
        kind = TableChangeKind.created;
        row = created;
      case UpdatedRow(before: final previous, :final after):
        kind = TableChangeKind.updated;
        row = after;
        before = previous;
      case DeletedRow(row: final deleted):
        kind = TableChangeKind.deleted;
        row = deleted;
    }
    await _engine.announce(
      id: change.id,
      kind: kind,
      at: change.at,
      row: jsonEncode(row.toJson()),
      before: before == null ? null : jsonEncode(before.toJson()),
    );
  }

  /// The events Valkey never took, by family of topics.
  static Counter get _lost => Metrics.counter(
    'scribe_realtime_events_lost_total',
    help: 'Events of a realtime table dropped after Valkey refused them.',
    labels: ['family'],
  );

  /// The time from the start of the transaction of a change to its event,
  /// in seconds, by family of topics.
  static Histogram get _delays => Metrics.histogram(
    'scribe_realtime_event_delay_seconds',
    help:
        'Time from the start of the transaction of a change to its '
        'realtime event, in seconds.',
    labels: ['family'],
  );
}

/// The bus, the log and the metrics of the realtime of the table [_name],
/// as the engine asks them.
final class _Host implements TableRealtimeHost {
  /// The name of the topics, the family of the metrics.
  final String _name;

  /// The host of the topics named [_name].
  _Host(this._name);

  @override
  Future<void> publish({required String name, required String? key, required String payload}) =>
      RealtimeBus.current.publishEncoded(
        topic: Topic(name: name, key: key),
        payload: payload,
      );

  @override
  void log(TableRealtimeLine line) {
    final logger = Logger(line.scope);
    switch (line.level) {
      case TableRealtimeLevel.info:
        logger.info(message: line.message, fields: line.fields);
      case TableRealtimeLevel.warning:
        logger.warning(message: line.message, fields: line.fields);
      case TableRealtimeLevel.error:
        logger.error(message: line.message, fields: line.fields);
    }
  }

  @override
  void delayed(double seconds) => TableRealtime._delays.observe(value: seconds, values: [_name]);

  @override
  void lost() => TableRealtime._lost.add(values: [_name]);
}
