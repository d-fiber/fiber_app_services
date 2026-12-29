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
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';
import 'package:fiber_backend_services/src/engine/services/call/mailbox.dart';
import 'package:fiber_backend_services/src/engine/services/http/rate_counter.dart';

/// The operations of `engine_services` this file calls.
abstract final class _Op {
  /// `ADMISSION_ADMIT`.
  static const int admit = 0x2010;

  /// `ADMISSION_UNPROVEN`.
  static const int unproven = 0x2011;
}

/// The kind of caller a route allows, as the engine admits it.
enum AdmittedCaller {
  /// Anyone, with nothing to prove.
  anonymous,

  /// An account a middleware proved.
  authenticated,

  /// Another service, with the internal secret.
  service,

  /// The sender of a webhook, whose signature the route checks.
  webhook,
}

/// How far the admission of a webhook went.
enum AdmissionStage {
  /// Nothing checked yet.
  start,

  /// The route accepted the signature.
  verified,

  /// The route refused the signature.
  unverified,

  /// The route refused the call itself, as unauthenticated.
  refused,
}

/// What to do with the quota of failed proofs of an address.
enum UnprovenQuotaStep {
  /// Read whether the address is blocked.
  block,

  /// Count a proof ahead of its check, refusing an address past its quota.
  reserve,

  /// Count a proof that failed.
  charge,

  /// Give back a proof counted ahead that held.
  release,
}

/// What the engine decided for a call.
sealed class AdmissionOutcome {
  /// An outcome.
  const AdmissionOutcome();
}

/// The call goes on; [proven] is the caller to record as proven, a
/// service or a webhook, when the host had not proved one.
final class AdmissionPass extends AdmissionOutcome {
  /// The caller to record, or null.
  final AdmittedCaller? proven;

  /// A call let in, recording [proven].
  const AdmissionPass(this.proven);
}

/// The call is refused by a counter: `429` with [message], or `503` when
/// [isLimiterDown], to try again after [retryAfter].
final class AdmissionRefused extends AdmissionOutcome {
  /// Whether the counter could not count, rather than the caller being
  /// over a limit.
  final bool isLimiterDown;

  /// The wait before another try.
  final Duration retryAfter;

  /// The message of the refusal.
  final String message;

  /// A refusal.
  const AdmissionRefused({required this.isLimiterDown, required this.retryAfter, required this.message});
}

/// The caller does not prove the kind its route allows: `401` with
/// [message].
final class AdmissionUnauthenticated extends AdmissionOutcome {
  /// The message of the refusal.
  final String message;

  /// A caller not proven.
  const AdmissionUnauthenticated(this.message);
}

/// The route refused the webhook itself; its refusal stands.
final class AdmissionRethrow extends AdmissionOutcome {
  /// The route's refusal.
  const AdmissionRethrow();
}

/// The route must check the signature of the webhook, then admit the
/// call again with what it found.
final class AdmissionVerify extends AdmissionOutcome {
  /// A webhook to verify.
  const AdmissionVerify();
}

/// Admits a call on [counter]: the quota of failed proofs of its
/// [address], the proof of the [caller] its route allows and the [rule]
/// of the route, decided whole by the engine.
///
/// [isIdentified] says whether a middleware already proved the caller, and
/// [account] the account it proved. A service proves itself when
/// [presented] is the internal [secret]. A webhook is admitted twice:
/// the first call answers [AdmissionVerify], and the second carries, in
/// [stage], what the route found in its signature.
///
/// ```dart
/// final outcome = await admit(
///   counter,
///   caller: AdmittedCaller.service,
///   isIdentified: false,
///   address: '203.0.113.7',
///   secret: secret,
///   presented: request.headers['x-internal-secret'],
///   rule: rule,
/// );
/// ```
Future<AdmissionOutcome> admit({
  required RateCounter counter,
  required AdmittedCaller caller,
  required bool isIdentified,
  AdmissionStage stage = AdmissionStage.start,
  String? address,
  String? account,
  String? secret,
  String? presented,
  CountedRule? rule,
}) async {
  final answer = await ServiceMailbox.call(_Op.admit, (arguments) {
    arguments
      ..u64(counter.handle)
      ..u8(caller.index)
      ..u8(stage.index)
      ..u8(isIdentified ? 1 : 0)
      ..optionalText(address)
      ..optionalText(account)
      ..optionalText(secret)
      ..optionalText(presented)
      ..u8(rule == null ? 0 : 1);
    if (rule != null) writeCountedRule(rule)(arguments);
  });
  return _outcome(answer: answer, counter: counter);
}

/// Applies [step] to the quota of failed proofs of [address] on [counter]:
/// an [AdmissionRefused] for an address past its quota when it reads or
/// reserves, an [AdmissionPass] otherwise.
///
/// ```dart
/// if (await unprovenQuota(counter: counter, step: UnprovenQuotaStep.block, address: ip) case AdmissionRefused refused) { ... }
/// ```
Future<AdmissionOutcome> unprovenQuota({
  required RateCounter counter,
  required UnprovenQuotaStep step,
  required String? address,
}) async {
  final answer = await ServiceMailbox.call(
    _Op.unproven,
    (arguments) => arguments
      ..u64(counter.handle)
      ..u8(step.index)
      ..optionalText(address),
  );
  return _outcome(answer: answer, counter: counter);
}

/// Reads an outcome, in the layout of the shape `admission`.
AdmissionOutcome _outcome({required KitReader answer, required RateCounter counter}) {
  reportRateEvents(answer: answer, onEvent: counter.onEvent);
  final outcome = switch (answer.u8()) {
    0 => AdmissionPass(switch (answer.u8()) {
      1 => AdmittedCaller.service,
      2 => AdmittedCaller.webhook,
      _ => null,
    }),
    1 => AdmissionRefused(
      isLimiterDown: answer.boolean(),
      retryAfter: Duration(microseconds: answer.i64()),
      message: answer.text(),
    ),
    2 => AdmissionUnauthenticated(answer.text()),
    3 => const AdmissionRethrow(),
    4 => const AdmissionVerify(),
    _ => throw readCountedRefusal(answer),
  };
  answer.end();
  return outcome;
}
