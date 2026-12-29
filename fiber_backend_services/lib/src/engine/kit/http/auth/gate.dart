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

/// The order of the checks a middleware of authentication runs on a
/// request, as the kit decides it, the same in every language.
///
/// The host reads the credentials, asks the quota of failed proofs, asks
/// the project who the credentials prove and answers; [AuthGate] says what
/// to do at each step. A password reserves a place in the quota before it
/// is checked and gives it back once it holds; a token or cookies only
/// meet the block of an address past its quota, and count a failure once
/// they prove no one.
///
/// ```dart
/// final gate = AuthGate(AuthCounting.afterFailure);
/// var step = gate.next(const AuthGateAnswer.nothing()); // AuthGateApplies
/// step = gate.next(const AuthGateAnswer.of(isYes: false)); // AuthGateSkip
/// ```
library;

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';
import 'package:meta/meta.dart';

/// The numbers of the operations of the checks of an authentication.
abstract final class _Op {
  /// `AUTH_GATE_NEXT`.
  static const int next = 0x1905;
}

/// How a middleware counts the failed proofs of an address.
enum AuthCounting {
  /// A failure counts once the credentials prove no one: a token, cookies.
  afterFailure,

  /// Each check reserves a place in the quota first, given back once the
  /// credentials hold: a password.
  beforeCheck,
}

/// Why [AuthGate] refuses a request.
enum AuthGateRefusal {
  /// It comes from another site with cookies; the screen answers it.
  crossSite,

  /// Its address is past its quota of failed proofs; the quota answers it.
  quota,

  /// It carries no credentials that read.
  unreadable,

  /// Its credentials prove no one.
  unknown,
}

/// What the host answers to the last step of an [AuthGate].
@immutable
final class AuthGateAnswer {
  /// The answer, null for none.
  final bool? _isYes;

  /// Nothing to say: the first call, and after [AuthGateSettle].
  const AuthGateAnswer.nothing() : _isYes = null;

  /// The yes or no a step asks for.
  const AuthGateAnswer.of({required bool this._isYes});
}

/// What the host does next for an [AuthGate].
sealed class AuthGateStep {
  /// A step of the checks.
  const AuthGateStep();
}

/// Asks whether the middleware applies to the request.
final class AuthGateApplies extends AuthGateStep {
  /// Asks whether the middleware applies.
  const AuthGateApplies();
}

/// Asks whether the request comes from a site its cookies may not act for.
final class AuthGateScreen extends AuthGateStep {
  /// Asks whether the request comes from another site.
  const AuthGateScreen();
}

/// Reads the credentials; answer whether they read.
final class AuthGateRead extends AuthGateStep {
  /// Reads the credentials.
  const AuthGateRead();
}

/// Asks the quota of failed proofs of the address, reserving a place when
/// [isReserved]; answer whether it refuses.
final class AuthGateAdmit extends AuthGateStep {
  /// Whether the check takes a place in the quota.
  final bool isReserved;

  /// Asks the quota.
  const AuthGateAdmit({required this.isReserved});
}

/// Finds who the credentials prove; answer whether they prove someone.
final class AuthGateFind extends AuthGateStep {
  /// Finds who the credentials prove.
  const AuthGateFind();
}

/// Counts a failed proof when [isCharge], gives back the place a proof that
/// held reserved otherwise; answer nothing.
final class AuthGateSettle extends AuthGateStep {
  /// Whether a failure is counted rather than a place given back.
  final bool isCharge;

  /// Settles the quota.
  const AuthGateSettle({required this.isCharge});
}

/// Hands the request to the route without authentication.
final class AuthGateSkip extends AuthGateStep {
  /// The middleware does not apply.
  const AuthGateSkip();
}

/// Hands the request to the route with the one the credentials prove.
final class AuthGatePass extends AuthGateStep {
  /// The credentials hold.
  const AuthGatePass();
}

/// Refuses the request for [refusal].
final class AuthGateRefuse extends AuthGateStep {
  /// Why.
  final AuthGateRefusal refusal;

  /// Refuses the request.
  const AuthGateRefuse(this.refusal);
}

/// The checks of one request, step by step, decided by the kit.
///
/// Each [next] takes the answer to the last step and gives the next one,
/// until [AuthGateSkip], [AuthGatePass] or [AuthGateRefuse]. The kit keeps
/// nothing between two calls: this object holds the one byte of state the
/// kit hands back, so a request costs no handle.
final class AuthGate {
  /// How the failed proofs of the address count.
  final AuthCounting counting;

  /// The state the kit gave at the last step, 0 before the first.
  int _state = 0;

  /// The checks of a request whose failed proofs count by [counting].
  AuthGate(this.counting);

  /// Takes [answer] to the last step and gives the next one.
  ///
  /// Throws a `KitFailure` when the answer is not one the last step asks
  /// for, or when the checks are over.
  AuthGateStep next(AuthGateAnswer answer) {
    final step = kitCall(
      op: _Op.next,
      write: (arguments) {
        arguments
          ..u8(counting.index)
          ..u8(_state);
        switch (answer._isYes) {
          case null:
            arguments.u8(0);
          case final isYes:
            arguments
              ..u8(1)
              ..u8(isYes ? 1 : 0);
        }
      },
    );
    _state = step.u8();
    return switch (step.u8()) {
      0 => const AuthGateApplies(),
      1 => const AuthGateScreen(),
      2 => const AuthGateRead(),
      3 => step.boolean() ? const AuthGateAdmit(isReserved: true) : const AuthGateAdmit(isReserved: false),
      4 => const AuthGateFind(),
      5 => step.boolean() ? const AuthGateSettle(isCharge: true) : const AuthGateSettle(isCharge: false),
      6 => const AuthGateSkip(),
      7 => const AuthGatePass(),
      8 => AuthGateRefuse(AuthGateRefusal.values[step.u8()]),
      final other => throw StateError('The kit gave an unknown step $other.'),
    };
  }
}
