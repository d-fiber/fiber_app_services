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
  /// `TOTP_CODE`.
  static const int code = 0x0501;

  /// `TOTP_MATCH`.
  static const int match = 0x0502;
}

/// The code of six digits, leading zeros kept, that [secret] gives for
/// [step] of an authenticator app (RFC 6238, HMAC-SHA1, thirty seconds).
///
/// ```dart
/// totpCode(secret: utf8.encode('12345678901234567890'), step: 1); // 287082
/// ```
String totpCode({required List<int> secret, required int step}) => kitCall(
  op: _Op.code,
  write: (arguments) => arguments
    ..bytes(secret)
    ..i64(step),
).text();

/// The step whose code [code] is, among the step of [now] and the one just
/// before and after it, or null when it is none of them or not six ASCII
/// digits.
///
/// Every candidate is compared in constant time, and all of them are, so
/// the time taken says nothing of which one matched.
///
/// ```dart
/// totpMatchingStep(secret: secret, code: '287082', now: DateTime.utc(1970, 1, 1, 0, 0, 59)); // 1
/// ```
int? totpMatchingStep({required List<int> secret, required String code, required DateTime now}) {
  final reader = kitCall(
    op: _Op.match,
    write: (arguments) => arguments
      ..bytes(secret)
      ..text(code)
      ..i64(now.millisecondsSinceEpoch ~/ 1000),
  );
  return reader.boolean() ? reader.i64() : null;
}
