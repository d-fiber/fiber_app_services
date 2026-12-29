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

/// The fixed statements of upkeep, as the kit writes them, read once.
final List<String> _fixed = () {
  final answer = kitCall(op: SchemaOp.upkeep, write: (_) {});
  return [answer.text(), answer.text(), answer.text()];
}();

/// The statement that removes at most `$2` changes of the history of the
/// table `$3` older than `$1` seconds, by the clock of Postgres.
///
/// A purge runs it in batches until a batch removes fewer than `$2`:
///
/// ```dart
/// await Postgres.execute(postgresHistoryPurgeSql, [keep.inSeconds, 1000, 'orders']);
/// ```
String get postgresHistoryPurgeSql => _fixed[0];

/// The statement that reads the last `$3` changes of the row of the table
/// `$1` whose key, as the history trigger wrote it, is `$2`, newest first:
/// `operation`, `actor`, `by_system`, `before`, `after` and `at`.
String get postgresHistoryReadSql => _fixed[1];

/// The statement that reads the number of rows of the table `$1`, a quoted
/// name, as Postgres last counted them in its statistics: -1 before the
/// table was ever analyzed.
String get postgresEstimatedRowsSql => _fixed[2];

/// [name] quoted for SQL, each part in double quotes, as a name is the one
/// thing written into the text of a statement rather than passed as a
/// parameter.
///
/// Throws an [ArgumentError] naming [name] when it is not a lower-case
/// identifier of at most 63 characters, optionally after a schema and a
/// dot: it is refused, never escaped.
///
/// ```dart
/// quotePostgresName('billing.invoices'); // '"billing"."invoices"'
/// ```
String quotePostgresName(String name) {
  final answer = kitCall(op: SchemaOp.quote, write: (arguments) => arguments.text(name));
  if (answer.u8() != 0) throw _refused(name);
  return answer.text();
}

/// The statement that removes at most `$2` rows of [table] whose [column]
/// is older than `$1` seconds, by the clock of Postgres; a batch of the
/// purge of the rows past their expiry.
///
/// Throws an [ArgumentError] naming [table], or else [column], when it is
/// not a lower-case identifier.
///
/// ```dart
/// await Postgres.execute(postgresExpiryPurgeSql(table: 'sessions', column: 'created_at'), [3600, 1000]);
/// ```
String postgresExpiryPurgeSql({required String table, required String column}) {
  final answer = kitCall(
    op: SchemaOp.expiryPurge,
    write: (arguments) => arguments
      ..text(table)
      ..text(column),
  );
  return switch (answer.u8()) {
    0 => answer.text(),
    1 => throw _refused(table),
    _ => throw _refused(column),
  };
}

/// The statement that computes the materialized view [view] again, through
/// the unique index of its key when [isConcurrent], so that reads go on
/// meanwhile, which a view without a key cannot do.
///
/// Throws an [ArgumentError] naming [view] when it is not a
/// lower-case identifier.
///
/// ```dart
/// postgresRefreshSql(view: 'daily_totals', isConcurrent: true); // 'REFRESH MATERIALIZED VIEW CONCURRENTLY "daily_totals"'
/// ```
String postgresRefreshSql({required String view, required bool isConcurrent}) {
  final answer = kitCall(
    op: SchemaOp.refresh,
    write: (arguments) => arguments
      ..text(view)
      ..u8(isConcurrent ? 1 : 0),
  );
  if (answer.u8() != 0) throw _refused(view);
  return answer.text();
}

/// The refusal of [name], which is not a lower-case identifier.
ArgumentError _refused(String name) => ArgumentError.value(name, 'name', 'is not a lower-case identifier');
