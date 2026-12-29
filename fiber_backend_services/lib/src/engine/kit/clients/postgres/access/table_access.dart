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

import 'dart:convert';
import 'dart:math' as math;

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';
import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/layout.dart';
import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/table_schema.dart';
import 'package:meta/meta.dart';

part 'query_statement.dart';

/// The operations of `engine_kit::clients::postgres::access::ops` this
/// file calls.
abstract final class _Op {
  /// `ACCESS_TABLE`.
  static const int table = 0x2401;

  /// `ACCESS_REACH`.
  static const int reach = 0x2402;

  /// `ACCESS_CLAIM`.
  static const int claim = 0x2403;

  /// `ACCESS_RUN`.
  static const int run = 0x2404;

  /// `ACCESS_UNREADABLE`.
  static const int unreadable = 0x2405;

  /// `ACCESS_WRITE`.
  static const int write = 0x2406;

  /// `ACCESS_INSERT`.
  static const int insert = 0x2407;

  /// `ACCESS_UPSERT`.
  static const int upsert = 0x2408;

  /// `ACCESS_UPDATE_KEYS`.
  static const int updateKeys = 0x2409;

  /// `ACCESS_EXPORT`.
  static const int export = 0x240A;

  /// `ACCESS_SETTINGS`.
  static const int settings = 0x240B;

  /// `COLUMN_BOUND`.
  static const int bound = 0x2410;
}

/// Who a statement on a table runs for, as the owner filter reads it.
///
/// A service and a webhook are proven callers but no account: they own
/// no row, as an anonymous caller.
///
/// ```dart
/// final caller = AccessCaller.account('a1', 'admin');
/// ```
final class AccessCaller {
  /// 0 outside, 1 anonymous, 2 an account.
  final int _kind;

  /// The account, for an account.
  final String? _id;

  /// Its role, for an account.
  final String? _role;

  /// Code outside any request: a cron, a job, a start-up.
  const AccessCaller.outside() : this._(kind: 0, id: null, role: null);

  /// A request whose caller is signed in to no account.
  const AccessCaller.anonymous() : this._(kind: 1, id: null, role: null);

  /// A request signed in to the account [id], of the role [role].
  const AccessCaller.account({required String id, required String role}) : this._(kind: 2, id: id, role: role);

  const AccessCaller._({required this._kind, required this._id, required this._role});

  /// Writes this caller in the layout of the shape `caller`.
  void _write(KitWriter arguments) {
    arguments.u8(_kind);
    if (_kind == 2) {
      arguments
        ..text(_id!)
        ..text(_role!);
    }
  }
}

/// A piece of a [SqlTemplate].
sealed class SqlSegment {
  /// A piece.
  const SqlSegment();
}

/// SQL, copied as it is.
final class SqlText extends SqlSegment {
  /// The SQL.
  final String sql;

  /// The SQL [sql].
  const SqlText(this.sql);
}

/// The parameter of the value the host holds at [index], such as the JSON
/// of the rows of a write.
final class SqlValue extends SqlSegment {
  /// Its index among the values the host passes.
  final int index;

  /// The value at [index].
  const SqlValue(this.index);
}

/// A parameter of the text [text], such as the account of the caller.
final class SqlParameter extends SqlSegment {
  /// The text.
  final String text;

  /// The text [text].
  const SqlParameter(this.text);
}

/// A statement, or a condition of one, whose parameters the host numbers
/// in the order its statement already holds.
///
/// ```dart
/// for (final segment in template.segments) {
///   switch (segment) {
///     case SqlText(:final sql): statement.write(sql);
///     case SqlValue(:final index): statement.writeParameter(values[index]);
///     case SqlParameter(:final text): statement.writeParameter(text);
///   }
/// }
/// ```
final class SqlTemplate {
  /// Its pieces, in order.
  final List<SqlSegment> segments;

  /// The template of [segments].
  const SqlTemplate(this.segments);

  /// The template at the head of [answer].
  SqlTemplate._read(KitReader answer)
    : segments = [
        for (var count = answer.u32(); count > 0; count--)
          switch (answer.u8()) {
            0 => SqlText(answer.text()),
            1 => SqlValue(answer.u32()),
            _ => SqlParameter(answer.text()),
          },
      ];

  /// Whether it holds nothing.
  bool get isEmpty => segments.isEmpty;
}

/// The rows a caller reaches on a table, which [TableAccess.reach]
/// decides.
sealed class AccessReach {
  /// A decision.
  const AccessReach();
}

/// Every row: the statement adds no condition.
final class EveryRow extends AccessReach {
  /// Every row.
  const EveryRow();
}

/// No row.
final class NoRow extends AccessReach {
  /// No row.
  const NoRow();
}

/// Code outside a request reached a table that belongs to its owners, a
/// defect of the program.
final class UnscopedReach extends AccessReach {
  /// The defect.
  const UnscopedReach();
}

/// The rows that meet [condition].
final class ReachedRows extends AccessReach {
  /// Their condition.
  final SqlTemplate condition;

  /// The rows of [condition].
  const ReachedRows(this.condition);
}

/// What becomes of a row a caller writes, which [TableAccess.claim]
/// decides.
sealed class AccessClaim {
  /// A decision.
  const AccessClaim();
}

/// The row is written as it is.
final class KeptRow extends AccessClaim {
  /// Kept.
  const KeptRow();
}

/// The row receives [owner], the caller, in [column].
final class FilledRow extends AccessClaim {
  /// The owner column.
  final String column;

  /// The account of the caller.
  final String owner;

  /// [owner] in [column].
  const FilledRow({required this.column, required this.owner});
}

/// The row is refused, as [message] says: it names another owner, or the
/// caller may write no row.
final class RefusedRow extends AccessClaim {
  /// The reason, which names no value.
  final String message;

  /// Refused, as [message] says.
  const RefusedRow(this.message);
}

/// Code outside a request wrote to a table that belongs to its owners.
final class UnscopedClaim extends AccessClaim {
  /// The defect.
  const UnscopedClaim();
}

/// A setting of the transaction the row-level security reads, such as
/// `fiber.owner`, with its value, empty for none.
final class AccessSetting {
  /// The name of the setting.
  final String name;

  /// Its value.
  final String value;

  /// [name] set to [value].
  const AccessSetting({required this.name, required this.value});
}

/// How a statement runs, which [TableAccess.run] decides.
final class AccessRun {
  /// Whether it only reads, by its first word.
  final bool isRead;

  /// The settings it runs under, or null when it runs plain, in one round
  /// trip: nothing it reaches reads them.
  final List<AccessSetting>? settings;

  /// Whether it runs past the owner filter, which the host journals.
  final bool isBypass;

  /// A statement that reads when [isRead], under [settings], journaled as
  /// a bypass when [isBypass].
  const AccessRun({required this.isRead, required this.settings, required this.isBypass});
}

/// A write on the rows of a query, for [TableAccess.write].
enum AccessWrite {
  /// Sets columns to the values of the JSON at index 0, and adds the
  /// numbers at index 1 and on.
  update,

  /// Deletes the rows, marked deleted on a table with a deletion mark.
  delete,

  /// Removes the rows for good.
  purge,

  /// Gives back the rows marked deleted.
  restore,

  /// Gives the rows to the owner in the JSON at index 0, past the owner
  /// filter.
  transfer,
}

/// What an insert does with a row whose key exists, for
/// [TableAccess.insert].
enum InsertConflict {
  /// Nothing: the insert fails.
  fail,

  /// It leaves the row as it is.
  ignore,

  /// It replaces the columns the caller may change, on a row it may write.
  replace,
}

/// What a write on a table answers.
sealed class AccessWritten {
  /// An answer.
  const AccessWritten();
}

/// An error of the program, which [message] explains: a write on a view,
/// a transfer on a table without owner.
final class WriteError extends AccessWritten {
  /// What went wrong.
  final String message;

  /// The error [message].
  const WriteError(this.message);
}

/// An argument the program got wrong, which [message] explains: an update
/// that sets nothing.
final class WriteInvalid extends AccessWritten {
  /// What went wrong.
  final String message;

  /// The wrong argument, as [message] says.
  const WriteInvalid(this.message);
}

/// A denial: the caller reaches no row to write.
final class WriteDenied extends AccessWritten {
  /// The reason, which names no value.
  final String message;

  /// Denied, as [message] says.
  const WriteDenied(this.message);
}

/// Nothing written: a restore on a table without a deletion mark.
final class WriteNothing extends AccessWritten {
  /// Nothing.
  const WriteNothing();
}

/// Code outside a request wrote to a table that belongs to its owners.
final class WriteUnscoped extends AccessWritten {
  /// The defect.
  const WriteUnscoped();
}

/// The statement of the write: [head], then the conditions of the query,
/// [also], [reach] and [deleted], each empty when it adds nothing.
final class WriteStatement extends AccessWritten {
  /// The statement before its `WHERE`, or the whole statement of an
  /// insert, an upsert or an update by keys.
  final SqlTemplate head;

  /// A condition the rows meet besides those of the query.
  final SqlTemplate also;

  /// The rows the caller reaches to write.
  final SqlTemplate reach;

  /// The condition that leaves out the rows marked deleted.
  final SqlTemplate deleted;

  /// The statement [head] and its conditions.
  const WriteStatement({required this.head, required this.also, required this.reach, required this.deleted});
}

/// The owner filter of one table and the statements of its writes,
/// decided by the kit from its description, built once and kept behind a
/// handle.
///
/// A route that forgets a `WHERE owner_id = ...` hands the rows of every
/// account to any caller, so the filter is written by the table: before
/// each statement, the table asks whose rows its caller reaches, which
/// owner a row it inserts receives, and under which settings of the
/// row-level security the statement runs.
///
/// ```dart
/// final access = TableAccess(schema: schema, owner: 'owner_id', keys: const ['id']);
/// switch (access.reach(const AccessCaller.account('a1', 'member'), unscoped: false, write: false)) {
///   case ReachedRows(:final condition):
///     print(condition.segments.length);
///   case _:
/// }
/// ```
final class TableAccess {
  /// The handle of the access in the kit.
  final int _handle;

  /// The error of any write on the table, a view, or null when it takes
  /// writes; a table checks it before it reads the values of a write.
  final String? writeRefusal;

  /// The JSON of a row under the alias `t`, with each `numeric` column as
  /// text and each column of limited readers null for any other caller.
  final String row;

  /// The access of [schema], whose client names [owner] as its owner
  /// column and [keys] as its key.
  ///
  /// Throws an [ArgumentError] for a name that is not a lower-case
  /// identifier.
  factory TableAccess({required TableSchema schema, required String? owner, required List<String> keys}) {
    final answer = schemaCall(
      op: _Op.table,
      write: (arguments) {
        writeTable(arguments: arguments, table: schema);
        arguments
          ..optionalText(owner)
          ..texts(keys);
      },
    );
    return TableAccess._(handle: answer.u64(), writeRefusal: answer.optionalText(), row: answer.text());
  }

  TableAccess._({required this._handle, required this.writeRefusal, required this.row}) {
    kitHandles.attach(this, _handle);
  }

  /// The rows [caller] reaches, to read, or to write when [isWriting], past the
  /// owner filter when [isUnscoped].
  AccessReach reach(AccessCaller caller, {required bool isUnscoped, required bool isWriting}) {
    final answer = _decide(
      op: _Op.reach,
      caller: caller,
      isUnscoped: isUnscoped,
      write: (arguments) => arguments.u8(isWriting ? 1 : 0),
    );
    return switch (answer.u8()) {
      0 => const EveryRow(),
      1 => const NoRow(),
      2 => const UnscopedReach(),
      _ => ReachedRows(SqlTemplate._read(answer)),
    };
  }

  /// What becomes of a row [caller] writes, past the owner filter when
  /// [isUnscoped], whose owner column holds [owner].
  AccessClaim claim(AccessCaller caller, {required bool isUnscoped, required Object? owner}) {
    final answer = _decide(
      op: _Op.claim,
      caller: caller,
      isUnscoped: isUnscoped,
      write: (arguments) {
        switch (owner) {
          case null:
            arguments.u8(0);
          case final String text:
            arguments
              ..u8(1)
              ..text(text);
          default:
            arguments.u8(2);
        }
      },
    );
    return switch (answer.u8()) {
      0 => const KeptRow(),
      1 => FilledRow(column: answer.text(), owner: answer.text()),
      2 => RefusedRow(answer.text()),
      _ => const UnscopedClaim(),
    };
  }

  /// How the statement [sql] runs for [caller], past the owner filter when
  /// [isSystem], [isScoped] when a condition of it reads a table with
  /// row-level security.
  AccessRun run(AccessCaller caller, {required bool isSystem, required bool isScoped, required String sql}) {
    final head = sql.substring(0, math.min(8, sql.length));
    final answer = _decide(
      op: _Op.run,
      caller: caller,
      isUnscoped: isSystem,
      write: (arguments) => arguments
        ..u8(isScoped ? 1 : 0)
        ..text(head),
    );
    final isRead = answer.boolean();
    if (answer.u8() == 0) return AccessRun(isRead: isRead, settings: null, isBypass: false);
    final isBypass = answer.boolean();
    return AccessRun(isRead: isRead, settings: _readSettings(answer), isBypass: isBypass);
  }

  /// Whether a statement that [isReading] and that Postgres refused with the
  /// SQLSTATE [code] is answered as a value its column cannot read.
  bool isUnreadable({required bool isReading, required String code}) => kitCall(
    op: _Op.unreadable,
    write: (arguments) => arguments
      ..u64(_handle)
      ..u8(isReading ? 1 : 0)
      ..text(code),
  ).boolean();

  /// The statement of [write] on the rows of a query, for [caller], past
  /// the owner filter when [isUnscoped], on the rows marked deleted too when
  /// the query says [isWithDeleted]; an update sets [columns] and adds to
  /// [increments].
  AccessWritten write(
    AccessCaller caller,
    AccessWrite write, {
    required bool isUnscoped,
    required bool isWithDeleted,
    List<String> columns = const [],
    List<String> increments = const [],
  }) => _written(
    _decide(
      op: _Op.write,
      caller: caller,
      isUnscoped: isUnscoped,
      write: (arguments) {
        arguments
          ..u8(isWithDeleted ? 1 : 0)
          ..u8(write.index);
        if (write == AccessWrite.update) {
          arguments
            ..texts(columns)
            ..texts(increments);
        }
      },
    ),
  );

  /// The statement that inserts rows setting [columns], each claimed
  /// first, for [caller], past the owner filter when [isUnscoped], doing
  /// [conflict] with a row whose key exists.
  AccessWritten insert(
    AccessCaller caller, {
    required bool isUnscoped,
    required InsertConflict conflict,
    required List<String> columns,
  }) => _written(
    _decide(
      op: _Op.insert,
      caller: caller,
      isUnscoped: isUnscoped,
      write: (arguments) => arguments
        ..u8(conflict.index)
        ..texts(columns),
    ),
  );

  /// The statement that inserts a row setting [columns], claimed first, or
  /// replaces the row with the same values in [conflict], for [caller],
  /// past the owner filter when [isUnscoped].
  AccessWritten upsert({
    required AccessCaller caller,
    required bool isUnscoped,
    required List<String> conflict,
    required List<String> columns,
  }) => _written(
    _decide(
      op: _Op.upsert,
      caller: caller,
      isUnscoped: isUnscoped,
      write: (arguments) => arguments
        ..texts(conflict)
        ..texts(columns),
    ),
  );

  /// The rows of the table named by their keys, the values of which the
  /// host holds at index 0 of the statement.
  ///
  /// ```dart
  /// final written = access.keys.update(caller, unscoped: false, columns: ['id', 'title']);
  /// ```
  TableAccessKeys get keys => TableAccessKeys._(this);

  /// The answer of a decision [op] for [caller], past the owner filter
  /// when [isUnscoped], with the arguments [write] adds.
  KitReader _decide({
    required int op,
    required AccessCaller caller,
    required bool isUnscoped,
    required void Function(KitWriter arguments) write,
  }) => schemaCall(
    op: op,
    write: (arguments) {
      arguments.u64(_handle);
      caller._write(arguments);
      arguments.u8(isUnscoped ? 1 : 0);
      write(arguments);
    },
  );

  /// The write at the head of [answer], in the layout of the shape
  /// `written`.
  static AccessWritten _written(KitReader answer) => switch (answer.u8()) {
    0 => WriteError(answer.text()),
    1 => WriteInvalid(answer.text()),
    2 => WriteDenied(answer.text()),
    3 => const WriteNothing(),
    4 => const WriteUnscoped(),
    _ => WriteStatement(
      head: SqlTemplate._read(answer),
      also: SqlTemplate._read(answer),
      reach: SqlTemplate._read(answer),
      deleted: SqlTemplate._read(answer),
    ),
  };
}

/// The settings at the head of [answer], each by name and value.
List<AccessSetting> _readSettings(KitReader answer) => [
  for (var count = answer.u32(); count > 0; count--) AccessSetting(name: answer.text(), value: answer.text()),
];

/// The settings of a statement outside a table, run for [caller], or past
/// the owner filter when [isSystem]: the row-level security reads them.
///
/// ```dart
/// final settings = accessSettings(caller: const AccessCaller.outside(), system: true);
/// // fiber.owner '', fiber.scope 'system', fiber.role ''
/// ```
List<AccessSetting> accessSettings({required AccessCaller caller, required bool isSystem}) => _readSettings(
  kitCall(
    op: _Op.settings,
    write: (arguments) {
      caller._write(arguments);
      arguments.u8(isSystem ? 1 : 0);
    },
  ),
);

/// A column of the rows an export gives.
final class ExportColumn {
  /// Its name.
  final String name;

  /// Whether its value is decrypted: the person it is about receives it.
  final bool isDecrypted;

  /// The column [name], decrypted when [isDecrypted].
  const ExportColumn({required this.name, required this.isDecrypted});
}

/// How the rows of one table an account owns are exported, page after
/// page in the order of the key.
///
/// [first] takes the account as `$1`; [after] also takes the key of the
/// last row read, as `$2` and on. A page shorter than [page] is the last.
///
/// ```dart
/// final export = tableExport(schema);
/// ```
final class TableExport {
  /// The statement of the first page.
  final String first;

  /// The statement of each next page.
  final String after;

  /// How many rows a page holds at most.
  final int page;

  /// How many columns of the key follow the row in each answer.
  final int keys;

  /// The columns of an exported row, in order, without the secrets.
  final List<ExportColumn> columns;

  /// The export of a table.
  const TableExport({
    required this.first,
    required this.after,
    required this.page,
    required this.keys,
    required this.columns,
  });
}

/// The export of [schema], or null when it has no owner column or no key:
/// a table shared through its members belongs to a group.
TableExport? tableExport(TableSchema schema) {
  final answer = schemaCall(
    op: _Op.export,
    write: (arguments) => writeTable(arguments: arguments, table: schema),
  );
  if (answer.u8() == 0) return null;
  return TableExport(
    first: answer.text(),
    after: answer.text(),
    page: answer.u32(),
    keys: answer.u32(),
    columns: [
      for (var count = answer.u32(); count > 0; count--)
        ExportColumn(name: answer.text(), isDecrypted: answer.boolean()),
    ],
  );
}

/// Why [value] does not fit a column of at most [length] characters, or
/// null; characters are counted as Postgres counts them.
///
/// ```dart
/// columnLengthProblem(value: '𝔸𝔹𝔸', length: 2); // holds at most 2 characters, not 3
/// ```
String? columnLengthProblem({required String value, required int length}) => _bound(
  kind: 0,
  write: (arguments) => arguments
    ..text(value)
    ..u32(length),
);

/// Why [value] does not fit a `numeric([precision], [scale])`, or null.
String? columnNumericProblem({required String value, required int precision, required int scale}) => _bound(
  kind: 1,
  write: (arguments) => arguments
    ..text(value)
    ..u32(precision)
    ..u32(scale),
);

/// Why [value] does not fit a `bit` of exactly [length] bits when
/// [isExact], or a `bit varying` of at most [length], or null.
String? columnBitsProblem({required String value, required int? length, required bool isExact}) => _bound(
  kind: 2,
  write: (arguments) {
    arguments.text(value);
    if (length == null) {
      arguments.u8(0);
    } else {
      arguments
        ..u8(1)
        ..u32(length);
    }
    arguments.u8(isExact ? 1 : 0);
  },
);

/// Why [value] does not fit an integer of [bits] bits, or null.
String? columnIntProblem({required int value, required int bits}) => _bound(
  kind: 3,
  write: (arguments) => arguments
    ..i64(value)
    ..u32(bits),
);

/// Why [value] is not from [min] to [max], or null; each bound is
/// optional.
String? columnRangeProblem({required num value, required num? min, required num? max}) => _bound(
  kind: 4,
  write: (arguments) {
    _writeNumber(arguments: arguments, value: value);
    for (final bound in [min, max]) {
      if (bound == null) {
        arguments.u8(0);
      } else {
        arguments.u8(1);
        _writeNumber(arguments: arguments, value: bound);
      }
    }
  },
);

/// Why [value] is not one of [values], or null.
String? columnOneOfProblem({required String value, required List<String> values}) => _bound(
  kind: 5,
  write: (arguments) => arguments
    ..text(value)
    ..texts(values),
);

/// Why [value] is blank, or null.
String? columnBlankProblem(String value) => _bound(kind: 6, write: (arguments) => arguments.text(value));

/// Why [value] does not hold [min] to [max] characters, or null.
String? columnCharactersProblem({required String value, required int min, required int max}) => _bound(
  kind: 7,
  write: (arguments) => arguments
    ..text(value)
    ..u32(min)
    ..u32(max),
);

/// The answer of the bound [kind] with the arguments [write] adds.
String? _bound({required int kind, required void Function(KitWriter arguments) write}) => kitCall(
  op: _Op.bound,
  write: (arguments) {
    arguments.u8(kind);
    write(arguments);
  },
).optionalText();

/// Writes [value] in the layout of the shape `number`.
void _writeNumber({required KitWriter arguments, required num value}) {
  if (value is int) {
    arguments
      ..u8(0)
      ..i64(value);
  } else {
    arguments
      ..u8(1)
      ..f64(value.toDouble());
  }
}

/// The rows of a [TableAccess] named by their keys, which
/// [TableAccess.keys] gives.
final class TableAccessKeys {
  /// The access of the table.
  final TableAccess _access;

  const TableAccessKeys._(this._access);

  /// The statement that updates the rows by their keys, each setting
  /// [columns], for [caller], past the owner filter when [isUnscoped]; the
  /// columns of the key find the rows and are not set.
  AccessWritten update({required AccessCaller caller, required bool isUnscoped, required List<String> columns}) =>
      TableAccess._written(
        _access._decide(
          op: _Op.updateKeys,
          caller: caller,
          isUnscoped: isUnscoped,
          write: (arguments) => arguments.texts(columns),
        ),
      );
}
