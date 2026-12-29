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

part of 'postgres.dart';

/// The operations of the reactions of `engine_services` this file calls.
abstract final class _ReactionOp {
  /// `REACTIONS_INITIALIZE`.
  static const int initialize = 0x2040;

  /// `REACTIONS_FOLLOW_FOR`.
  static const int followFor = 0x2041;

  /// `REACTIONS_INSTALL`.
  static const int install = 0x2042;

  /// `REACTIONS_DELIVER`.
  static const int deliver = 0x2043;

  /// `REACTIONS_RUN`.
  static const int run = 0x2044;

  /// `REACTIONS_WAKE`.
  static const int wake = 0x2045;

  /// `REACTIONS_STOP`.
  static const int stop = 0x2046;

  /// `REACTIONS_FOLLOW`.
  static const int follow = 0x2047;

  /// `REACTIONS_STREAM`.
  static const int stream = 0x2048;

  /// `REACTIONS_BACKLOG`.
  static const int backlog = 0x2049;

  /// `REACTIONS_RETRY_FAILED`.
  static const int retryFailed = 0x204A;

  /// `REACTIONS_DISPOSE`.
  static const int dispose = 0x204B;
}

/// The failures of the reactions past those of a statement.
abstract final class _ReactionRefused {
  /// A state the host throws as a [StateError].
  static const int state = 9;

  /// An argument refused, which the host throws as an [ArgumentError].
  static const int argument = 10;
}

/// What a change did to its row.
enum PostgresRowOperation {
  /// An insert, `INSERT`.
  insert,

  /// An update, `UPDATE`.
  update,

  /// A delete, `DELETE`.
  delete,
}

/// A change of a row the engine hands its host to react to.
final class PostgresChange {
  /// The number of the change in the outbox, which a reaction run twice
  /// keys on.
  final int id;

  /// The table changed.
  final String table;

  /// What the change did to the row.
  final PostgresRowOperation operation;

  /// When the change was captured.
  final DateTime at;

  /// The row before the change, as its JSON decodes, null for an insert.
  final Object? before;

  /// The row after the change, as its JSON decodes, null for a delete.
  final Object? after;

  /// The change numbered [id], made by [operation] on [table] at [at], its
  /// rows [before] and [after].
  const PostgresChange({
    required this.id,
    required this.table,
    required this.operation,
    required this.at,
    required this.before,
    required this.after,
  });
}

/// A table that carries reactions, as an installation declares it.
final class PostgresReactionTable {
  /// The name of the table.
  final String table;

  /// The operations captured: those reacted to, and every one for a table
  /// a follower follows.
  final Set<PostgresRowOperation> operations;

  /// The operations a reaction of the project waits for, a part of
  /// [operations]; a change of another only reaches its followers.
  final Set<PostgresRowOperation> reacted;

  /// The `numeric` columns, copied as text so that no digit is lost.
  final List<String> textColumns;

  /// The tables whose writes may change the rows of this one.
  final List<String> parents;

  /// The table [table], whose changes of [operations] are captured, those
  /// of [reacted] waited for by a reaction of the project, its
  /// [textColumns] copied as text, a write on one of [parents] waking the
  /// delivery too.
  const PostgresReactionTable({
    required this.table,
    required this.operations,
    required this.reacted,
    this.textColumns = const [],
    this.parents = const [],
  });
}

/// Where the statements of the reactions run: the pool, the settings each
/// of its transactions sets, and the time past which a statement is logged
/// as slow.
final class PostgresReactionSession {
  /// The pool the statements run on.
  final PostgresPoolHandle pool;

  /// The settings each transaction sets, none outside a pooler that needs
  /// them.
  final List<PostgresSetting> settings;

  /// The time past which a statement is logged as slow.
  final Duration slowQuery;

  /// The session on [pool], with [settings], logging a statement slower
  /// than [slowQuery].
  const PostgresReactionSession({
    required this.pool,
    this.settings = const [],
    this.slowQuery = const Duration(milliseconds: 500),
  });

  /// Writes this session as the engine reads it.
  void _write(KitWriter arguments) {
    arguments.u64(pool._handle);
    _writeSettings(arguments: arguments, settings: settings);
    arguments.i64(slowQuery.inMilliseconds);
  }

  /// Writes this session as the engine reads one: the handle of its pool,
  /// its settings and the milliseconds of a slow statement.
  @internal
  void writeTo(KitWriter arguments) => _write(arguments);
}

/// The error the failure [answer] of a statement stands for, as a
/// statement that failed throws it.
@internal
Object postgresFailureOf(List<int> answer) {
  final reader = KitReader(Uint8List.fromList(answer));
  try {
    switch (reader.u8()) {
      case _ReactionRefused.state:
        return StateError(reader.text());
      case _ReactionRefused.argument:
        return ArgumentError.value(reader.text(), reader.text(), reader.text());
      case final code:
        _fail(code: code, answer: reader);
    }
  } on Object catch (error) {
    return error;
  }
}

/// What the reactions tell their host as they work.
sealed class PostgresReactionEvent {
  /// An event.
  const PostgresReactionEvent();
}

/// A line the reactions ask their host to log.
final class PostgresReactionLine extends PostgresReactionEvent {
  /// The scope of the logger, such as `trigger`.
  final String scope;

  /// How grave the line is.
  final PostgresReactionLevel level;

  /// What happened.
  final String message;

  /// What the line carries, in order.
  final Map<String, Object?> fields;

  /// The line [message] of [scope] at [level], with [fields].
  const PostgresReactionLine({
    required this.scope,
    required this.level,
    required this.message,
    required this.fields,
  });
}

/// How grave a [PostgresReactionLine] is.
enum PostgresReactionLevel {
  /// Something worth knowing.
  info,

  /// Something that went wrong and will be tried again.
  warning,

  /// Something that went wrong for good.
  error,
}

/// A table whose follow lapsed: its followers wait for changes nobody
/// captures, and must follow it again.
final class PostgresFollowLapsed extends PostgresReactionEvent {
  /// The table.
  final String table;

  /// The follow of [table] lapsed.
  const PostgresFollowLapsed(this.table);
}

/// What an installation of the captures answered.
final class PostgresInstalled {
  /// The tables whose committed writes wake the delivery: each table
  /// captured, and each one whose writes may change the rows of one.
  final Set<String> wakers;

  /// The tables whose capture copies an operation only while some instance
  /// follows them, the only ones a follow waits for.
  final Set<String> followable;

  /// The installation whose captures [wakers] wake, and whose capture of
  /// each of [followable] copies an operation only while it is followed.
  const PostgresInstalled({required this.wakers, required this.followable});
}

/// What a follow answered.
final class PostgresFollow {
  /// Whether the capture copied every change already: false when no
  /// instance followed the table until now.
  final bool isFollowed;

  /// Whether this call started the follow, the one whose followers a lapse
  /// concerns.
  final bool isStarted;

  /// The follow that found every change copied already when [isFollowed],
  /// started by this call when [isStarted].
  const PostgresFollow({required this.isFollowed, required this.isStarted});
}

/// How many changes wait, since when, and how many failed.
final class PostgresBacklog {
  /// The changes waiting, counted up to the limit of the policy.
  final int waiting;

  /// When the oldest change waiting was captured, null when none waits.
  final DateTime? oldest;

  /// The changes that failed every attempt, counted up to the same limit.
  final int failed;

  /// The backlog of [waiting] changes, the oldest of [oldest], and [failed]
  /// changes that failed every attempt.
  const PostgresBacklog({required this.waiting, required this.oldest, required this.failed});
}

/// The reactions of one instance to the changes of its tables, which the
/// engine installs, delivers from the outbox and follows, handing each
/// change to `onChange`.
///
/// The host keeps only the code of the reactions: the engine calls
/// `onChange` for each change it claimed, on the isolates serving the lane
/// of these reactions, and counts the change as delivered once it
/// completes; what it throws is the reason the change is tried again. It
/// asks `stillFollowed` which of the tables this instance follows a
/// client still follows.
///
/// ```dart
/// final reactions = await PostgresReactions.initialize(
///   onChange: (change) => print(change.id),
///   stillFollowed: (tables) => [for (final _ in tables) true],
/// );
/// await reactions.install(session, [const PostgresReactionTable(table: 'orders', operations: {PostgresRowOperation.insert}, reacted: {PostgresRowOperation.insert})]);
/// unawaited(reactions.run(session));
/// ```
final class PostgresReactions {
  /// The number of the reactions in Rust.
  final int _handle;

  /// The lane whose tasks this isolate runs.
  late final ServiceLane _lane;

  /// What the lapses and the lines of the extensions of the follows go to.
  void Function(PostgresReactionEvent event)? _onLapse;

  /// The stream of the lapses in flight, once a follow started it.
  ServiceStream? _lapses;

  /// Whether [dispose] ran.
  bool _isDisposed = false;

  /// The reactions the engine set up with [initialized], their tasks run by
  /// [onChange] and [stillFollowed].
  PostgresReactions._({
    required KitReader initialized,
    required FutureOr<void> Function(PostgresChange change) onChange,
    required List<bool> Function(List<String> tables) stillFollowed,
  }) : _handle = initialized.u64() {
    _lane = ServiceMailbox.serve(
      initialized.u32(),
      (task) => _run(payload: task.payload, onChange: onChange, stillFollowed: stillFollowed),
    );
    initialized.end();
  }

  /// Reactions whose changes go to [onChange], asking [stillFollowed]
  /// which tables a client still follows, ready once this completes.
  static Future<PostgresReactions> initialize({
    required FutureOr<void> Function(PostgresChange change) onChange,
    required List<bool> Function(List<String> tables) stillFollowed,
  }) async => PostgresReactions._(
    initialized: kitCall(op: _ReactionOp.initialize, write: (_) {}),
    onChange: onChange,
    stillFollowed: stillFollowed,
  );

  /// Runs the task [payload] of the lane: a change for [onChange], or the
  /// tables to ask [stillFollowed] about.
  static Future<List<int>> _run({
    required Uint8List payload,
    required FutureOr<void> Function(PostgresChange change) onChange,
    required List<bool> Function(List<String> tables) stillFollowed,
  }) async {
    final task = KitReader(payload);
    if (task.u8() == 1) {
      final tables = task.texts();
      return [
        for (final isFollowed in stillFollowed(tables))
          if (isFollowed) 1 else 0,
      ];
    }
    final change = PostgresChange(
      id: task.i64(),
      table: task.text(),
      operation: PostgresRowOperation.values[task.u8()],
      at: _value(task)! as DateTime,
      before: _value(task),
      after: _value(task),
    );
    await onChange(change);
    return const [];
  }

  /// Follows the tables [lease] ahead, extended every [renewal], instead of
  /// the policy, for a test that waits for a follow to end; the follows held are
  /// forgotten.
  void followFor({required Duration lease, required Duration renewal}) => kitCall(
    op: _ReactionOp.followFor,
    write: (arguments) => arguments
      ..u64(_handle)
      ..i64(lease.inMilliseconds)
      ..i64(renewal.inMilliseconds),
  );

  /// Installs the captures of [declared] on [session] and answers the
  /// tables whose committed writes wake the delivery and those a follow
  /// waits for; [onEvent] hears the lines to log.
  ///
  /// Writes the function, the trigger and the follow sequence of each
  /// table only when they differ from the catalog, in one transaction
  /// behind an advisory lock, and drops the captures and the changes no
  /// release declared within the lease of a declaration.
  ///
  /// Throws a [StateError] naming a table that does not exist, and what
  /// Postgres throws.
  Future<PostgresInstalled> install({
    required PostgresReactionSession session,
    required List<PostgresReactionTable> declared,
    void Function(PostgresReactionEvent event)? onEvent,
  }) async {
    final answer = await _stream(
      op: _ReactionOp.install,
      onEvent: onEvent,
      write: (arguments) {
        arguments.u64(_handle);
        session._write(arguments);
        arguments.u32(declared.length);
        for (final table in declared) {
          arguments
            ..text(table.table)
            ..u8(_bits(table.operations))
            ..u8(_bits(table.reacted))
            ..texts(table.textColumns)
            ..texts(table.parents);
        }
      },
    );
    final installed = PostgresInstalled(wakers: answer.texts().toSet(), followable: answer.texts().toSet());
    answer.end();
    return installed;
  }

  /// Takes one turn of the delivery on [session] and answers how many
  /// changes it claimed; [onEvent] hears the lines to log.
  Future<int> deliver({
    required PostgresReactionSession session,
    void Function(PostgresReactionEvent event)? onEvent,
  }) async {
    final answer = await _stream(
      op: _ReactionOp.deliver,
      onEvent: onEvent,
      write: (arguments) {
        arguments.u64(_handle);
        session._write(arguments);
      },
    );
    final claimed = answer.u32();
    answer.end();
    return claimed;
  }

  /// Runs the delivery on [session] until [stop], and completes once the
  /// turn in flight finished; completes at once when it runs already.
  /// [onEvent] hears the lines to log.
  Future<void> run({
    required PostgresReactionSession session,
    void Function(PostgresReactionEvent event)? onEvent,
  }) async {
    final answer = await _stream(
      op: _ReactionOp.run,
      onEvent: onEvent,
      write: (arguments) {
        arguments.u64(_handle);
        session._write(arguments);
      },
    );
    answer.end();
  }

  /// Takes the next turn of the delivery now, or right after the one
  /// running; does nothing while the delivery is stopped.
  void wake() => kitCall(op: _ReactionOp.wake, write: (arguments) => arguments.u64(_handle));

  /// Stops the delivery, the turn in flight finishing, and forgets the
  /// follows.
  void stop() => kitCall(op: _ReactionOp.stop, write: (arguments) => arguments.u64(_handle));

  /// Makes the capture of [table] copy every change once this completes,
  /// on [session], and keeps it so while the `stillFollowed` of these reactions says a client
  /// follows it; [onEvent] hears the lines to log, and from now on the
  /// lapses of the follows and the lines of their extensions.
  ///
  /// Throws what Postgres throws when the follow cannot be recorded.
  Future<PostgresFollow> follow({
    required PostgresReactionSession session,
    required String table,
    void Function(PostgresReactionEvent event)? onEvent,
  }) async {
    _onLapse = onEvent;
    _lapses ??= ServiceMailbox.stream(
      _ReactionOp.stream,
      (arguments) => arguments.u64(_handle),
      (event) => _onLapse?.call(_event(event)),
    )..done.ignore();
    final answer = await _stream(
      op: _ReactionOp.follow,
      onEvent: onEvent,
      write: (arguments) {
        arguments.u64(_handle);
        session._write(arguments);
        arguments.text(table);
      },
    );
    final follow = PostgresFollow(isFollowed: answer.boolean(), isStarted: answer.boolean());
    answer.end();
    return follow;
  }

  /// Whether [dispose] ran, after which these reactions are forgotten.
  bool get isDisposed => _isDisposed;

  /// Stops the delivery and the follows, and forgets these reactions; does
  /// nothing the second time.
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    kitCall(op: _ReactionOp.dispose, write: (arguments) => arguments.u64(_handle));
    _lane.leave();
    _lapses = null;
  }

  /// How many changes wait on [session], since when, and how many failed;
  /// [onEvent] hears the lines to log.
  static Future<PostgresBacklog> backlog({
    required PostgresReactionSession session,
    void Function(PostgresReactionEvent event)? onEvent,
  }) async {
    final answer = await _stream(op: _ReactionOp.backlog, onEvent: onEvent, write: session._write);
    final backlog = PostgresBacklog(
      waiting: answer.i64(),
      oldest: answer.boolean() ? DateTime.fromMicrosecondsSinceEpoch(answer.i64(), isUtc: true) : null,
      failed: answer.i64(),
    );
    answer.end();
    return backlog;
  }

  /// Gives every failed change on [session] its attempts again, and
  /// answers how many; [onEvent] hears the lines to log.
  static Future<int> retryFailed({
    required PostgresReactionSession session,
    void Function(PostgresReactionEvent event)? onEvent,
  }) async {
    final answer = await _stream(op: _ReactionOp.retryFailed, onEvent: onEvent, write: session._write);
    final retried = answer.i64();
    answer.end();
    return retried;
  }

  /// Runs the streaming operation [op], its arguments written by [write],
  /// its events to [onEvent], and answers its answer past its code, or
  /// throws its failure.
  static Future<KitReader> _stream({
    required int op,
    required void Function(PostgresReactionEvent event)? onEvent,
    required void Function(KitWriter arguments) write,
  }) async {
    final answer = await ServiceMailbox.stream(op, write, (event) => onEvent?.call(_event(event))).done;
    switch (answer.u8()) {
      case 0:
        return answer;
      case _ReactionRefused.state:
        throw StateError(answer.text());
      case _ReactionRefused.argument:
        throw ArgumentError.value(answer.text(), answer.text(), answer.text());
      case final code:
        _fail(code: code, answer: answer);
    }
  }

  /// The event [event] holds.
  static PostgresReactionEvent _event(KitReader event) {
    if (event.u8() == 1) return PostgresFollowLapsed(event.text());
    final scope = event.text();
    final level = PostgresReactionLevel.values[event.u8() - 1];
    final message = event.text();
    final fields = <String, Object?>{
      for (var count = event.u32(); count > 0; count--) event.text(): _logValue(event),
    };
    return PostgresReactionLine(scope: scope, level: level, message: message, fields: fields);
  }

  /// The next value of a field of a line, as the engine writes it.
  static Object? _logValue(KitReader event) => switch (event.u8()) {
    0 => null,
    1 => event.boolean(),
    2 => event.i64(),
    3 => event.f64(),
    _ => event.text(),
  };

  /// The set of [operations] as the engine reads it, one bit per case.
  static int _bits(Set<PostgresRowOperation> operations) => operations.fold(
    0,
    (bits, operation) => bits | (1 << operation.index),
  );
}
