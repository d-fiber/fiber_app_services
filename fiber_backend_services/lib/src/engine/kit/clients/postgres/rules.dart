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

/// The operations of `engine_kit::op` this file calls.
abstract final class _Op {
  /// `SQLSTATE_VERDICT`.
  static const int sqlStateVerdict = 0x1F01;

  /// `SQL_VERB`.
  static const int sqlVerb = 0x1F02;
}

/// What a write answers for a SQLSTATE, as `engine_kit` decides it.
final class SqlStateVerdict {
  const SqlStateVerdict._(this.isRefused, this.isUnavailable, this.kind, this.message, this.warning);

  /// Whether the code is a refusal of the write.
  final bool isRefused;

  /// Whether the database did not answer in time.
  final bool isUnavailable;

  /// The kind of the refusal, `conflict` say, when it is one.
  final String? kind;

  /// The message of the refusal, when it is one.
  final String? message;

  /// The warning to log, when the refusal deserves one.
  final String? warning;

  /// Whether the code is a fault of the program, neither a refusal nor a
  /// silent database.
  bool get isFault => !isRefused && !isUnavailable;
}

/// The verdict for the SQLSTATE [code].
///
/// ```dart
/// sqlStateVerdict('23505').kind; // conflict
/// ```
SqlStateVerdict sqlStateVerdict(String code) {
  final answer = kitCall(_Op.sqlStateVerdict, (arguments) => arguments.text(code));
  return switch (answer.u8()) {
    1 => SqlStateVerdict._(true, false, answer.text(), answer.text(), answer.optionalText()),
    2 => const SqlStateVerdict._(false, true, null, null, null),
    _ => const SqlStateVerdict._(false, false, null, null, null),
  };
}

/// The verb of a statement and whether it only reads.
final class SqlVerb {
  const SqlVerb._(this.verb, this.isReadOnly);

  /// The verb in capitals, past comments and common table expressions,
  /// null for a statement without a word.
  final String? verb;

  /// Whether the statement only reads: a `SELECT`, `VALUES`, `TABLE`,
  /// `SHOW` or `EXPLAIN` that calls no function that could write. Any
  /// doubt counts as a write.
  final bool isReadOnly;
}

/// The verb of [sql] and whether it only reads.
///
/// ```dart
/// sqlVerb('-- note\nDELETE FROM t').verb; // DELETE
/// sqlVerb('SELECT f_purge()').isReadOnly; // false
/// ```
SqlVerb sqlVerb(String sql) {
  final answer = kitCall(_Op.sqlVerb, (arguments) => arguments.text(sql));
  return SqlVerb._(answer.optionalText(), !answer.boolean());
}
