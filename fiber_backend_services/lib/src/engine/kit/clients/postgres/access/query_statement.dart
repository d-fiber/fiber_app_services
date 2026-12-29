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

part of 'table_access.dart';

/// `QUERY_STATEMENT`, the operation this file calls.
const int _queryStatement = 0x2501;

/// What a query ends with, the statement [QueryWriter] compiles.
sealed class QueryEnd {
  /// An end.
  const QueryEnd();

  /// Writes this end, each value it compares with added to [values].
  void _write({required KitWriter arguments, required List<Object?> values});
}

/// The lock a read takes on its rows until its transaction ends.
enum QueryLock {
  /// No lock.
  none,

  /// `FOR UPDATE OF t`.
  forUpdate,

  /// `FOR UPDATE OF t SKIP LOCKED`.
  skipLocked,
}

/// The rows of a query, at most [limit] after [offset], the plan rather
/// than the rows when [isExplain], locked by [lock].
///
/// A page by cursor, [isKeyset], follows the order with the key and reads
/// after the row of [after] when it is given.
final class QueryRows extends QueryEnd {
  /// The most rows read.
  final int limit;

  /// The rows skipped, none at zero.
  final int offset;

  /// Whether the plan is read.
  final bool isExplain;

  /// The lock the rows take.
  final QueryLock lock;

  /// Whether it is a page by cursor.
  final bool isKeyset;

  /// The cursor of the row the page starts after.
  final String? after;

  /// The rows of a query.
  const QueryRows({
    required this.limit,
    this.offset = 0,
    this.isExplain = false,
    this.lock = QueryLock.none,
    this.isKeyset = false,
    this.after,
  });

  @override
  void _write({required KitWriter arguments, required List<Object?> values}) {
    arguments
      ..u8(0)
      ..u8(isExplain ? 1 : 0)
      ..u32(limit)
      ..u32(offset)
      ..u8(lock.index);
    if (isKeyset) {
      arguments
        ..u8(1)
        ..optionalText(after);
    } else {
      arguments.u8(0);
    }
  }
}

/// [count] rows of a query at random.
final class QuerySample extends QueryEnd {
  /// How many rows.
  final int count;

  /// [count] rows at random.
  const QuerySample(this.count);

  @override
  void _write({required KitWriter arguments, required List<Object?> values}) => arguments
    ..u8(1)
    ..u32(count);
}

/// The [aggregates] of every row of a query.
final class QueryAggregates extends QueryEnd {
  /// The aggregates read, in order.
  final List<QueryAggregate> aggregates;

  /// The [aggregates] of the rows.
  const QueryAggregates(this.aggregates);

  @override
  void _write({required KitWriter arguments, required List<Object?> values}) {
    arguments.u8(2);
    _writeAggregates(arguments: arguments, aggregates: aggregates);
  }
}

/// Whether a row of a query exists.
final class QueryExists extends QueryEnd {
  /// Whether a row exists.
  const QueryExists();

  @override
  void _write({required KitWriter arguments, required List<Object?> values}) => arguments.u8(3);
}

/// How many rows of a query hold each value of [column].
final class QueryCounts extends QueryEnd {
  /// The column counted by.
  final String column;

  /// The counts by value of [column].
  const QueryCounts(this.column);

  @override
  void _write({required KitWriter arguments, required List<Object?> values}) => arguments
    ..u8(4)
    ..text(column);
}

/// The groups of a query made by [keys], each reading [aggregates], kept
/// by [having], at most [limit] of them.
final class QueryGroups extends QueryEnd {
  /// What the groups are made by.
  final List<QueryGroupKey> keys;

  /// The aggregates read of each group.
  final List<QueryAggregate> aggregates;

  /// The conditions a group meets.
  final List<QueryHaving> having;

  /// The most groups read.
  final int limit;

  /// The groups of a query.
  const QueryGroups({required this.keys, required this.aggregates, required this.having, required this.limit});

  @override
  void _write({required KitWriter arguments, required List<Object?> values}) {
    arguments
      ..u8(5)
      ..u32(keys.length);
    for (final key in keys) {
      key._write(arguments);
    }
    _writeAggregates(arguments: arguments, aggregates: aggregates);
    arguments.u32(having.length);
    for (final condition in having) {
      condition.aggregate._write(arguments);
      values.add(condition.value);
      arguments
        ..u8(condition.operator)
        ..u32(values.length - 1);
    }
    arguments.u32(limit);
  }
}

/// The write [write] on the rows of a query, the rows read back when
/// [isReturning]; an update sets [columns] and adds to [increments].
///
/// The values of the write come first among the values of the
/// [QueryWriter]: the JSON of the columns, then the number of each
/// increment.
final class QueryWrites extends QueryEnd {
  /// The write.
  final AccessWrite write;

  /// The columns an update sets.
  final List<String> columns;

  /// The columns an update adds to.
  final List<String> increments;

  /// Whether the rows written are read back.
  final bool isReturning;

  /// The write [write].
  const QueryWrites({
    required this.write,
    this.columns = const [],
    this.increments = const [],
    this.isReturning = false,
  });

  @override
  void _write({required KitWriter arguments, required List<Object?> values}) {
    arguments
      ..u8(6)
      ..u8(write.index);
    if (write == AccessWrite.update) {
      arguments
        ..texts(columns)
        ..texts(increments);
    }
    arguments.u8(isReturning ? 1 : 0);
  }
}

/// The condition of a query alone, which tells two conditions apart.
final class QueryConditionAlone extends QueryEnd {
  /// The condition alone.
  const QueryConditionAlone();

  @override
  void _write({required KitWriter arguments, required List<Object?> values}) => arguments.u8(7);
}

/// The kinds of a [QueryAggregate].
enum QueryAggregateKind {
  /// `count(*)`.
  count,

  /// The distinct values that are not null of a column.
  countDistinct,

  /// The sum of a column, zero over no row.
  sum,

  /// The sum of a column as text, so that no digit is lost.
  sumText,

  /// The mean of a column.
  average,

  /// The least value of a column.
  least,

  /// The greatest value of a column.
  greatest,
}

/// An aggregate of the rows of a query or of a group: [kind] of [column].
///
/// Two aggregates of the same kind and column are equal, so that a host
/// that records what a selection asks can tell a later run that asks
/// something else.
@immutable
final class QueryAggregate {
  /// What it computes.
  final QueryAggregateKind kind;

  /// The column it reads.
  final String column;

  /// The aggregate [kind] of [column], empty for a count.
  const QueryAggregate({required this.kind, this.column = ''});

  /// Writes this aggregate in the layout of the shape `aggregate`.
  void _write(KitWriter arguments) => arguments
    ..u8(kind.index)
    ..text(column);

  @override
  bool operator ==(Object other) => other is QueryAggregate && other.kind == kind && other.column == column;

  @override
  int get hashCode => Object.hash(kind, column);
}

/// What a group is made by: a column, or a time cut to a unit.
final class QueryGroupKey {
  /// The column.
  final String column;

  /// The unit of a time, or null for a column.
  final int? unit;

  /// The column [column], as it is.
  const QueryGroupKey.column(this.column) : unit = null;

  /// The time [column] cut to [unit], 0 an hour, 1 a day, 2 a week, 3 a
  /// month, 4 a year.
  const QueryGroupKey.time({required this.column, required int this.unit});

  /// Writes this key: a `u8` 0 and its column, or 1, its column and its
  /// unit.
  void _write(KitWriter arguments) {
    final unit = this.unit;
    if (unit == null) {
      arguments
        ..u8(0)
        ..text(column);
    } else {
      arguments
        ..u8(1)
        ..text(column)
        ..u8(unit);
    }
  }
}

/// A condition on an aggregate of a group: [aggregate] compared by
/// [operator] with [value].
final class QueryHaving {
  /// The aggregate compared.
  final QueryAggregate aggregate;

  /// The operator, 0 `=`, 1 `<>`, 2 `<`, 3 `<=`, 4 `>`, 5 `>=`.
  final int operator;

  /// The value, sent as a parameter.
  final Object? value;

  /// The condition on [aggregate].
  const QueryHaving({required this.aggregate, required this.operator, required this.value});
}

/// Writes [aggregates] behind their count.
void _writeAggregates({required KitWriter arguments, required List<QueryAggregate> aggregates}) {
  arguments.u32(aggregates.length);
  for (final aggregate in aggregates) {
    aggregate._write(arguments);
  }
}

/// What [QueryWriter.compile] answers: the statement, or what the host
/// throws instead.
sealed class QueryAnswer {
  /// An answer.
  const QueryAnswer();
}

/// A statement ready to run: [sql] with its [parameters], run as [run]
/// says.
final class QueryCompiled extends QueryAnswer {
  /// Its SQL, each parameter `$n`.
  final String sql;

  /// Its parameters, in order.
  final List<Object?> parameters;

  /// Whether it only reads, the settings it runs under and whether it is
  /// journaled as a bypass.
  final AccessRun run;

  /// The statement.
  const QueryCompiled({required this.sql, required this.parameters, required this.run});
}

/// An error of the program, which a `StateError` of [message] reports.
final class QueryStateError extends QueryAnswer {
  /// What went wrong.
  final String message;

  /// The error [message].
  const QueryStateError(this.message);
}

/// A wrong argument, which an `ArgumentError` of [message] reports.
final class QueryArgumentError extends QueryAnswer {
  /// What went wrong.
  final String message;

  /// The wrong argument [message].
  const QueryArgumentError(this.message);
}

/// A wrong [value] of the argument [name], as [message] says.
final class QueryValueError extends QueryAnswer {
  /// The value refused.
  final String value;

  /// The name of the argument.
  final String name;

  /// Why it is refused.
  final String message;

  /// The wrong [value].
  const QueryValueError({required this.value, required this.name, required this.message});
}

/// A table of owners, [table], reached outside a request.
final class QueryUnscoped extends QueryAnswer {
  /// Its name.
  final String table;

  /// The table [table].
  const QueryUnscoped(this.table);
}

/// A write the caller may not make, as [message] says.
final class QueryDenied extends QueryAnswer {
  /// The reason, which names no value.
  final String message;

  /// Denied, as [message] says.
  const QueryDenied(this.message);
}

/// A write that writes nothing.
final class QueryNothing extends QueryAnswer {
  /// Nothing.
  const QueryNothing();
}

/// A cursor the query did not give.
final class QueryForgedCursor extends QueryAnswer {
  /// The forged cursor.
  const QueryForgedCursor();
}

/// The whole statement of a query, compiled by the kit in one call.
///
/// The host writes the end of the query and its state, then the tree of
/// its condition node by node, in prefix order: a node that holds others
/// says how many follow. Each value goes to [values] and the tree names it
/// by its index; the answer gives the parameters back in the order of the
/// statement.
///
/// ```dart
/// final writer = QueryWriter(access: access, caller: const AccessCaller.outside(), end: const QueryRows(limit: 1001), unscoped: true, transaction: false)
///   ..all(2)
///   ..compare(column: 'status', operator: 0, value: 'paid')
///   ..nullCheck(column: 'note', isNull: true);
/// final answer = writer.compile() as QueryCompiled;
/// answer.sql; // SELECT ... WHERE ((("status" = $1 AND "note" IS NULL))) LIMIT $2
/// ```
final class QueryWriter {
  /// The arguments written so far.
  final KitWriter _arguments = KitWriter();

  /// The values the statement names, in the order they were added.
  final List<Object?> values;

  /// Whether a node of the condition was written.
  bool _isConditional = false;

  /// The statement [end] of a query on the table of [access], or of a
  /// condition alone without it, for [caller], past the owner filter when
  /// [isUnscoped], inside a transaction when [isTransaction].
  ///
  /// [values] are those of a write, which its statement names first.
  QueryWriter({
    required TableAccess? access,
    required AccessCaller caller,
    required QueryEnd end,
    required bool isUnscoped,
    required bool isTransaction,
    List<String> distinct = const [],
    List<String> orderColumns = const [],
    List<bool> orderDescending = const [],
    Map<String, bool> nullsFirst = const {},
    bool isWithDeleted = false,
    List<Object?> values = const [],
  }) : values = [...values] {
    _arguments.u64(access?._handle ?? 0);
    caller._write(_arguments);
    _arguments
      ..u8(isUnscoped ? 1 : 0)
      ..u8(isTransaction ? 1 : 0);
    end._write(arguments: _arguments, values: this.values);
    _arguments
      ..texts(distinct)
      ..u32(orderColumns.length);
    for (var index = 0; index < orderColumns.length; index++) {
      _arguments
        ..text(orderColumns[index])
        ..u8(orderDescending[index] ? 1 : 0);
    }
    _arguments.u32(nullsFirst.length);
    nullsFirst.forEach(
      (column, first) => _arguments
        ..text(column)
        ..u8(first ? 1 : 0),
    );
    _arguments.u8(isWithDeleted ? 1 : 0);
  }

  /// Marks the presence of a condition before its first node.
  KitWriter _node(int tag) {
    if (!_isConditional) {
      _isConditional = true;
      _arguments.u8(1);
    }
    return _arguments..u8(tag);
  }

  /// The index of [value], once added.
  int _value(Object? value) {
    values.add(value);
    return values.length - 1;
  }

  /// [column] compared by [operator], 0 `=` to 5 `>=`, with [value].
  void compare({required String column, required int operator, required Object? value}) => _node(0)
    ..text(column)
    ..u8(operator)
    ..u32(_value(value));

  /// [left] compared by [operator] with [right], of the same row.
  void columns({required String left, required int operator, required String right}) => _node(1)
    ..text(left)
    ..u8(operator)
    ..text(right);

  /// [column] null, or not null unless [isNull].
  void nullCheck({required String column, required bool isNull}) => _node(2)
    ..text(column)
    ..u8(isNull ? 1 : 0);

  /// [column] one of the list [values], sent as one array.
  void among({required String column, required Object? values}) => _node(3)
    ..text(column)
    ..u32(_value(values));

  /// [column] holding the literal [text]: at its start for [match] 0,
  /// anywhere for 1, anywhere whatever the case for 2.
  void text({required String column, required int match, required String text}) => _node(4)
    ..text(column)
    ..u8(match)
    ..text(text);

  /// The list [column] sharing a value with [values] for [operator] 0, or
  /// holding them all for 1.
  void array({required String column, required int operator, required Object? values}) => _node(5)
    ..text(column)
    ..u8(operator)
    ..u32(_value(values));

  /// The `jsonb` [column] having the key [value] for [operator] 0, or
  /// holding the JSON [value] for 1.
  void json({required String column, required int operator, required Object? value}) => _node(6)
    ..text(column)
    ..u8(operator)
    ..u32(_value(value));

  /// Every one of the [count] conditions that follow.
  void all(int count) => _node(7).u32(count);

  /// At least one of the [count] conditions that follow.
  void any(int count) => _node(8).u32(count);

  /// The rows where the condition that follows is false or null.
  void not() => _node(9);

  /// No row.
  void nothing() => _node(10);

  /// The rows whose [column] holds, or does not unless [isExisting], a
  /// [target] of the rows of the table of [table] that meet the [count]
  /// conditions that follow.
  void related({
    required TableAccess table,
    required String column,
    required String target,
    required bool isExisting,
    required int count,
  }) => _node(11)
    ..u64(table._handle)
    ..text(column)
    ..text(target)
    ..u8(isExisting ? 1 : 0)
    ..u32(count);

  /// The statement, compiled in one call of the kit.
  ///
  /// Throws an [ArgumentError] for a call the kit cannot read, such as a
  /// policy that names no test.
  QueryAnswer compile() {
    if (!_isConditional) _arguments.u8(0);
    final written = _arguments.finish();
    final answer = schemaCall(op: _queryStatement, write: (arguments) => arguments.append(written));
    return switch (answer.u8()) {
      0 => _compiled(answer),
      1 => QueryStateError(answer.text()),
      2 => QueryArgumentError(answer.text()),
      3 => QueryValueError(value: answer.text(), name: answer.text(), message: answer.text()),
      4 => QueryUnscoped(answer.text()),
      5 => QueryDenied(answer.text()),
      6 => const QueryNothing(),
      _ => const QueryForgedCursor(),
    };
  }

  /// The statement at the head of [answer], its parameters read from
  /// [values] and from the cursor.
  QueryCompiled _compiled(KitReader answer) {
    final sql = answer.text();
    final count = answer.u32();
    final sources = List<int>.filled(count * 2, 0);
    final texts = <int, Object?>{};
    for (var index = 0; index < count; index++) {
      final kind = answer.u8();
      sources[index * 2] = kind;
      switch (kind) {
        case 0 || 3:
          sources[index * 2 + 1] = answer.u32();
        case 1:
          texts[index] = answer.text();
        default:
          texts[index] = answer.i64();
      }
    }
    final isRead = answer.boolean();
    List<AccessSetting>? settings;
    var isBypass = false;
    if (answer.u8() == 1) {
      isBypass = answer.boolean();
      settings = _readSettings(answer);
    }
    final cursorJson = answer.optionalText();
    final cursor = cursorJson == null ? const <Object?>[] : jsonDecode(cursorJson) as List<Object?>;
    final parameters = [
      for (var index = 0; index < count; index++)
        switch (sources[index * 2]) {
          0 => values[sources[index * 2 + 1]],
          3 => cursor[sources[index * 2 + 1]],
          _ => texts[index],
        },
    ];
    return QueryCompiled(
      sql: sql,
      parameters: parameters,
      run: AccessRun(isRead: isRead, settings: settings, isBypass: isBypass),
    );
  }
}
