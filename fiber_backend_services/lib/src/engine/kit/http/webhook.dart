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
  /// `WEBHOOK_STANDARD_VERIFY`.
  static const int standard = 0x0701;

  /// `WEBHOOK_HMAC_VERIFY`.
  static const int hmac = 0x0702;
}

/// Whether a request of Standard Webhooks, which Svix, Resend and Clerk
/// send, carries a signature of [body] made with [secret], checked at
/// [now].
///
/// [id], [timestamp] and [signatures] are the headers `webhook-id`,
/// `webhook-timestamp` and `webhook-signature`. The signature list holds
/// `v1,` entries separated by spaces, each the base64 HMAC-SHA256 of
/// `<id>.<timestamp>.<body>`, and one match is enough. The key is the
/// base64 of [secret] after its `whsec_` prefix; a key that does not
/// decode answers false. A timestamp older than five minutes, or ahead by
/// more than thirty seconds, answers false, so a replayed request is
/// refused once it ages. Every comparison takes the same time whatever the
/// signature presented.
///
/// ```dart
/// verifyStandardWebhook(
///   secret: 'whsec_MfKQ9r8GKYqrTwjUPD8ILPZIo2LaLaSw',
///   id: 'msg_p5jXN8AQM9LWM0D4loKWxJek',
///   timestamp: '1614265330',
///   signatures: 'v1,g0hM9SsE+OTPJTGt/tmIKtSyZlE3uFJELVlNIOLJ1OE=',
///   body: '{"test": 2432232314}',
///   now: DateTime.fromMillisecondsSinceEpoch(1614265330000),
/// ); // true
/// ```
bool verifyStandardWebhook({
  required String secret,
  required String id,
  required String timestamp,
  required String signatures,
  required String body,
  required DateTime now,
}) => kitCall(
  op: _Op.standard,
  write: (arguments) => arguments
    ..text(secret)
    ..text(id)
    ..text(timestamp)
    ..text(signatures)
    ..text(body)
    ..i64(now.millisecondsSinceEpoch ~/ 1000),
).boolean();

/// Whether [presented] is the HMAC-SHA256 of [body] under [secret] as
/// UTF-8, in 64 hexadecimal characters of either case, optionally after
/// `sha256=`.
///
/// This form carries no timestamp, so it does not stop a replay. The
/// comparison takes the same time whatever the signature presented.
///
/// ```dart
/// verifyHmacWebhook(
///   secret: 'hmac-key',
///   presented: 'sha256=d753a78118a5ec6b1dd5ffaa0011526bd420f2da66e64b16ff9eb735bf1ac654',
///   body: '{"é":1}',
/// ); // true
/// ```
bool verifyHmacWebhook({
  required String secret,
  required String presented,
  required String body,
}) => kitCall(
  op: _Op.hmac,
  write: (arguments) => arguments
    ..text(secret)
    ..text(presented)
    ..text(body),
).boolean();
