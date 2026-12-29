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

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';
import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/layout.dart';
import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/table_schema.dart';

/// The operations of `engine_kit::op` this file calls.
abstract final class _Op {
  /// `VERIFY_START`.
  static const int start = 0x1401;

  /// `VERIFY_NEXT`.
  static const int next = 0x1402;
}

/// The rows of each statement of a [VerificationGroup], every cell a text
/// or null, or null for a transaction that failed on an error of the
/// server.
typedef VerificationAnswer = List<List<List<String?>>>?;

/// A verification of a database against the tables a project declares,
/// whose queries and judgement the kit writes for every language.
///
/// The kit does no I/O. The host asks [next] for the groups of statements
/// to run, runs each of them, and hands their rows back to the following
/// [next], until the step is a [VerificationDone]: the differences that
/// stop the server, each with the SQL that would close it, and the
/// warnings its log carries. A group with [VerificationGroup.isTransaction]
/// runs in one transaction, answered null when the server refuses one of
/// its statements; any other failure ends the verification.
///
/// ```dart
/// final verification = SchemaVerification(tables: schemas, columnKeys: true, searchKey: false);
/// var step = verification.next(const []);
/// while (step case VerificationRun(:final groups)) {
///   step = verification.next([for (final group in groups) await run(group)]);
/// }
/// final done = step as VerificationDone;
/// ```
final class SchemaVerification {
  /// The handle of the verification in the kit.
  final int _handle;

  /// A verification of [tables], with `DATABASE_ENCRYPTION_KEYS` set when
  /// [isColumnKeys] and `DATABASE_SEARCH_KEY` when [isSearchKey].
  ///
  /// Throws an [ArgumentError] when a name of a table is not a lower-case
  /// identifier.
  factory SchemaVerification({
    required List<TableSchema> tables,
    required bool isColumnKeys,
    required bool isSearchKey,
  }) => SchemaVerification._(
    schemaCall(
      op: _Op.start,
      write: (arguments) {
        arguments
          ..u8((isColumnKeys ? 1 : 0) | (isSearchKey ? 2 : 0))
          ..u32(tables.length);
        for (final table in tables) {
          writeTable(arguments: arguments, table: table);
        }
      },
    ).u64(),
  );

  /// A verification held by the kit under [_handle].
  SchemaVerification._(this._handle) {
    kitHandles.attach(this, _handle);
  }

  /// The next step, from the [answers] of the groups of the previous one,
  /// in their order, none for the first call.
  ///
  /// Throws an [ArgumentError] for answers that do not match the groups
  /// asked for, or a call after the report.
  VerificationStep next(List<VerificationAnswer> answers) {
    final answer = schemaCall(
      op: _Op.next,
      write: (arguments) {
        arguments
          ..u64(_handle)
          ..u32(answers.length);
        for (final group in answers) {
          arguments.u8(group == null ? 0 : 1);
          if (group == null) continue;
          arguments.u32(group.length);
          for (final rows in group) {
            arguments.u32(rows.length);
            for (final row in rows) {
              arguments.u32(row.length);
              for (final cell in row) {
                arguments.optionalText(cell);
              }
            }
          }
        }
      },
    );
    return answer.u8() == 0 ? _run(answer) : _done(answer);
  }

  /// The groups at the head of [answer].
  static VerificationRun _run(KitReader answer) => VerificationRun([
    for (var groups = answer.u32(); groups > 0; groups--)
      VerificationGroup(
        isTransaction: answer.boolean(),
        statements: [
          for (var statements = answer.u32(); statements > 0; statements--)
            VerificationStatement(
              sql: answer.text(),
              parameters: [
                for (var count = answer.u32(); count > 0; count--) answer.optionalText(),
              ],
              isSimple: answer.boolean(),
            ),
        ],
      ),
  ]);

  /// The report at the head of [answer].
  static VerificationDone _done(KitReader answer) => VerificationDone(
    differences: [
      for (var count = answer.u32(); count > 0; count--)
        VerifiedDifference(what: answer.text(), sql: answer.optionalText()),
    ],
    warnings: [
      for (var count = answer.u32(); count > 0; count--)
        VerificationWarning(
          message: answer.text(),
          fields: {
            for (var fields = answer.u32(); fields > 0; fields--) answer.text(): answer.text(),
          },
        ),
    ],
  );
}

/// What [SchemaVerification.next] gives.
sealed class VerificationStep {
  /// A step.
  const VerificationStep();
}

/// The groups the host runs before the next step.
final class VerificationRun extends VerificationStep {
  /// The groups, in order; the next step takes one answer for each.
  final List<VerificationGroup> groups;

  /// The step of [groups].
  const VerificationRun(this.groups);
}

/// The report, once every check has run.
final class VerificationDone extends VerificationStep {
  /// The differences, in the order the checks found them: the server
  /// first, then each table in turn.
  final List<VerifiedDifference> differences;

  /// The warnings, for the log.
  final List<VerificationWarning> warnings;

  /// The report of [differences] and [warnings].
  const VerificationDone({required this.differences, required this.warnings});
}

/// Statements the host runs one after the other.
final class VerificationGroup {
  /// Whether the statements run in one transaction, whose failure on an
  /// error of the server is answered null.
  final bool isTransaction;

  /// The statements, in order.
  final List<VerificationStatement> statements;

  /// The group of [statements], in one transaction when [isTransaction].
  const VerificationGroup({
    required this.isTransaction,
    required this.statements,
  });
}

/// A statement the host runs, every parameter sent as `text`.
final class VerificationStatement {
  /// The SQL, with `$1` markers.
  final String sql;

  /// The parameters, each a text or null.
  final List<String?> parameters;

  /// Whether the SQL holds several statements, sent by the simple protocol
  /// without parameters, whose rows are not read.
  final bool isSimple;

  /// The statement [sql] on [parameters], several statements by the
  /// simple protocol when [isSimple].
  const VerificationStatement({
    required this.sql,
    required this.parameters,
    required this.isSimple,
  });
}

/// A difference between the declarations and the database.
final class VerifiedDifference {
  /// What differs, in a sentence.
  final String what;

  /// The SQL that would close the difference, or null when a person must
  /// decide.
  final String? sql;

  /// The difference [what], closed by [sql] when given.
  const VerifiedDifference({required this.what, required this.sql});
}

/// A database that serves the declarations through a slower path, which
/// the log names.
final class VerificationWarning {
  /// What the log line says.
  final String message;

  /// The fields of the log line, in order: the table, and the SQL of the
  /// migration that would make the warning go.
  final Map<String, String> fields;

  /// The warning [message] with [fields].
  const VerificationWarning({required this.message, required this.fields});
}
