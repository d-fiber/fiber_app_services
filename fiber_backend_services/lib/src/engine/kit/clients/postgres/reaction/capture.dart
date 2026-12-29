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

/// The operations of `engine_kit::op` this file calls.
abstract final class _Op {
  /// `CAPTURE_SQL`.
  static const int sql = 0x1301;
}

/// A change of a row a capture fires on.
enum CapturedOperation {
  /// An insert, `INSERT`.
  insert,

  /// An update, `UPDATE`.
  update,

  /// A delete, `DELETE`.
  delete,
}

/// The function and the trigger that copy each change of a watched table
/// into `__trigger_outbox__`, as the kit writes them for every language.
///
/// The installation compares [source], [rowType] and the settings of the
/// function with the catalog and writes [createFunction] and
/// [createTrigger] only when they differ; the instances reading the same
/// database therefore find each other's capture identical and leave it in
/// place.
///
/// ```dart
/// final capture = CaptureSql(
///   schema: 'public',
///   table: 'orders',
///   textColumns: ['total'],
///   operations: {CapturedOperation.insert},
///   followed: {},
/// );
/// capture.rowType; // 5
/// ```
final class CaptureSql {
  /// The name of the function, `__trigger_<table>__`.
  final String function;

  /// The name of the sequence that says until when the table is followed,
  /// `__follow_<table>__`.
  final String followSequence;

  /// The type of the trigger as `pg_trigger.tgtype` stores it.
  final int rowType;

  /// The body of the function, as `pg_proc.prosrc` holds it.
  final String source;

  /// The statement that creates or replaces the function.
  final String createFunction;

  /// The statement that creates the trigger on each row.
  final String createTrigger;

  /// The capture of [operations] on [table] in [schema], whose
  /// [textColumns] are copied as text, those of [followed] only while the
  /// table is followed.
  ///
  /// Throws an [ArgumentError] when a name is not a lower-case identifier.
  factory CaptureSql({
    required String schema,
    required String table,
    required List<String> textColumns,
    required Set<CapturedOperation> operations,
    required Set<CapturedOperation> followed,
  }) {
    final KitReader answer;
    try {
      answer = kitCall(
        op: _Op.sql,
        write: (arguments) => arguments
          ..text(schema)
          ..text(table)
          ..texts(textColumns)
          ..u8(_bits(operations))
          ..u8(_bits(followed)),
      );
    } on KitFailure catch (failure) {
      if (failure.kind == KitFailureKind.invalid) {
        throw ArgumentError(failure.message);
      }
      rethrow;
    }
    return CaptureSql._(
      function: answer.text(),
      followSequence: answer.text(),
      rowType: answer.u32(),
      source: answer.text(),
      createFunction: answer.text(),
      createTrigger: answer.text(),
    );
  }

  /// A capture of the values the kit gave.
  const CaptureSql._({
    required this.function,
    required this.followSequence,
    required this.rowType,
    required this.source,
    required this.createFunction,
    required this.createTrigger,
  });

  /// The set of [operations] as the kit reads it, one bit per case.
  static int _bits(Set<CapturedOperation> operations) => operations.fold(
    0,
    (bits, operation) => bits | (1 << operation.index),
  );
}
