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

/// The operation of this file, by its number in the contract.
abstract final class _Op {
  /// `SUPPRESSION_STATEMENTS`.
  static const int statements = 0x3601;
}

/// The statements of `__mail_suppressions__`, the list of addresses the
/// mail no longer sends to, each kept by its fingerprint, the SHA-256 of
/// the address in lower case.
///
/// ```dart
/// await sql(suppressionStatements.lift, [fingerprint]);
/// ```
final class SuppressionStatements {
  /// The fingerprints held among some: the fingerprints as an array of
  /// texts; answers the column `address_hash`.
  final String among;

  /// An address held back: its fingerprint and the reason; an address
  /// already held keeps its first reason.
  final String suppress;

  /// An address lifted: its fingerprint.
  final String lift;

  /// The three statements, as the kit gives them.
  const SuppressionStatements({required this.among, required this.suppress, required this.lift});
}

/// The statements of the list of suppressed addresses, read from the kit
/// once.
final SuppressionStatements suppressionStatements = _read();

SuppressionStatements _read() {
  final statements = kitCall(op: _Op.statements, write: (_) {}).texts();
  return SuppressionStatements(among: statements[0], suppress: statements[1], lift: statements[2]);
}
