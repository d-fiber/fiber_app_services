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
  /// `OWN_TABLES`.
  static const int own = 0x1502;
}

/// The owners of the tables of scribe, in the order a host creates them:
/// the database and the reactions first, then each capability.
const List<String> ownTableOwners = [
  'database',
  'trigger',
  'mail',
  'auth',
  'storage',
  'queue',
  'cron',
];

/// The statements that create the tables of [owner], one of
/// [ownTableOwners], each safe to run again on a database that holds what
/// it creates.
///
/// A host runs them at each start, under the lock of its migrations and
/// before the migrations of the project, and records nothing: the tables
/// of scribe are not versioned migrations. A project keeps its database
/// when it moves from one language to another, so the kit writes them
/// once, the same in every language.
///
/// Throws an [ArgumentError] for any other owner.
///
/// ```dart
/// ownTablesOf('cron'); // CREATE TABLE IF NOT EXISTS __cron_state__ (...
/// ```
String ownTablesOf(String owner) {
  final KitReader answer;
  try {
    answer = kitCall(op: _Op.own, write: (arguments) => arguments.text(owner));
  } on KitFailure catch (failure) {
    if (failure.kind == KitFailureKind.invalid) {
      throw ArgumentError(failure.message);
    }
    rethrow;
  }
  return answer.text();
}
