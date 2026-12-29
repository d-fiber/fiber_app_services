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
import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/layout.dart';
import 'package:fiber_backend_services/src/engine/kit/clients/postgres/schema/table_schema.dart';

/// The operations of `engine_kit::op` this file calls.
abstract final class _Op {
  /// `REACTION_TABLE`.
  static const int table = 0x1302;

  /// `REACTION_RETRY_DELAY`.
  static const int retryDelay = 0x1303;
}

/// The tables a write on which may change the rows of [table], described
/// by [schema], through a key that cascades, sets null or sets the default,
/// so that a write on them wakes the delivery of its reactions too.
///
/// Throws an [ArgumentError] for a view, which Postgres fires no row
/// trigger on, a table of the server, whose name starts with `__`, or a
/// table whose name is longer than 51 characters, since the name of its
/// capture must fit the 63 bytes of a name.
///
/// ```dart
/// reactionParents(table: 'orders', schema: ordersSchema); // ['customers']
/// ```
List<String> reactionParents({required String table, required TableSchema schema}) {
  final answer = schemaCall(
    op: _Op.table,
    write: (arguments) {
      arguments.text(table);
      writeTable(arguments: arguments, table: schema);
    },
  );
  if (answer.u8() == 0) return answer.texts();
  throw ArgumentError.value(table, 'table', answer.text());
}

/// The wait after the [attempt]th failed attempt of a reaction: the first
/// retry of the policy, doubled at each attempt, up to its longest.
///
/// ```dart
/// reactionRetryDelay(1); // 10 seconds
/// reactionRetryDelay(3); // 40 seconds
/// ```
Duration reactionRetryDelay(int attempt) => Duration(
  milliseconds: kitCall(op: _Op.retryDelay, write: (arguments) => arguments.i64(attempt)).i64(),
);
