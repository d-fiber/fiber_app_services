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

/// The second factors of the accounts of `auth`, as the kit keeps them: the
/// authenticator app of an account, its secret sealed for the account and
/// the address its QR code carries, the codes it accepts once, and the
/// recovery codes, drawn and hashed by the kit.
///
/// The host keeps the rows: it writes what [MfaFactors.newApp] and
/// [MfaFactors.newRecoveryCodes] answer, and hands back what it read.
///
/// ```dart
/// final factors = MfaFactors(tokenSecret);
/// final app = factors.newApp('acc', email: 'ada@example.com', issuer: 'Fiber');
/// // store app.sealed, show app.uri as a QR code
/// final step = factors.accept('acc', MfaApp(sealed: app.sealed, isConfirmed: false, lastStep: 0),
///     isConfirming: true, code: '123456', now: DateTime.now());
/// ```
library;

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';
import 'package:meta/meta.dart';

/// The numbers of the operations of the second factors.
abstract final class _Op {
  /// Opens the factors of a server.
  static const int factors = 0x2C01;

  /// Starts an app.
  static const int newApp = 0x2C02;

  /// Judges a code of an app.
  static const int accept = 0x2C03;

  /// Draws recovery codes.
  static const int newRecoveryCodes = 0x2C04;

  /// Hashes a recovery code presented.
  static const int recoveryCodeDigest = 0x2C05;
}

/// The app of an account as its row holds it.
@immutable
final class MfaApp {
  /// The secret as the row keeps it, sealed for its account.
  final String? sealed;

  /// Whether a first code confirmed it.
  final bool isConfirmed;

  /// The last step accepted, 0 before any.
  final int lastStep;

  /// An app whose secret is [sealed], if any, that a first code confirmed
  /// when [isConfirmed], and whose last step accepted is [lastStep].
  const MfaApp({required this.sealed, required this.isConfirmed, required this.lastStep});
}

/// A new app: what its row keeps and what its owner is shown.
@immutable
final class NewMfaApp {
  /// The secret sealed for the account.
  final String sealed;

  /// The secret in base32, for a person who types it.
  final String secret;

  /// The `otpauth://` address its QR code carries.
  final String uri;

  /// The app whose secret is [sealed] for its row, [secret] in base32 for
  /// its owner, and [uri] for a QR code.
  const NewMfaApp({required this.sealed, required this.secret, required this.uri});
}

/// A recovery code drawn, as its owner reads it and as its row keeps it.
@immutable
final class MfaRecoveryCode {
  /// The code, written `ABCDE-FGHIJ`.
  final String code;

  /// The digest its row keeps.
  final String digest;

  /// The [code] its owner reads, whose row keeps [digest].
  const MfaRecoveryCode({required this.code, required this.digest});
}

/// The second factors of a server, keyed with its token secret: a key
/// derived from it seals the secrets of the apps, and it keys the digests
/// of the recovery codes.
final class MfaFactors {
  /// The handle of the factors in the kit.
  final int _handle;

  /// The factors of the token secret [tokenSecret].
  MfaFactors(String tokenSecret)
    : _handle = kitCall(op: _Op.factors, write: (arguments) => arguments.text(tokenSecret)).u64() {
    kitHandles.attach(this, _handle);
  }

  /// A new app for [account], named in the app by its [email], or else its
  /// [phone], or else its identifier, at [issuer], with a secret of the
  /// system sealed for [account].
  NewMfaApp newApp(String account, {required String? email, required String? phone, required String issuer}) {
    final reader = kitCall(
      op: _Op.newApp,
      write: (arguments) => arguments
        ..u64(_handle)
        ..text(account)
        ..optionalText(email)
        ..optionalText(phone)
        ..text(issuer),
    );
    return NewMfaApp(sealed: reader.text(), secret: reader.text(), uri: reader.text());
  }

  /// The step [code] spends of [app], the app of [account] or null when it
  /// has none, at [now]; null when it opens nothing.
  ///
  /// The app must be confirmed, or not yet when [isConfirming]; the code
  /// must be the code of the step of [now] or of the one just before or
  /// after, and that step later than the last one accepted. The host
  /// writes the step only where the last one is still below it, in the
  /// same statement, so a code presented twice at once opens once.
  int? accept({
    required String account,
    required MfaApp? app,
    required bool isConfirming,
    required String code,
    required DateTime now,
  }) {
    final reader = kitCall(
      op: _Op.accept,
      write: (arguments) {
        arguments
          ..u64(_handle)
          ..text(account);
        if (app == null) {
          arguments.u8(0);
        } else {
          arguments
            ..u8(1)
            ..optionalText(app.sealed)
            ..u8(app.isConfirmed ? 1 : 0)
            ..i64(app.lastStep);
        }
        arguments
          ..u8(isConfirming ? 1 : 0)
          ..text(code)
          ..i64(now.millisecondsSinceEpoch);
      },
    );
    return reader.boolean() ? reader.i64() : null;
  }

  /// A new set of recovery codes, each with the digest its row keeps.
  List<MfaRecoveryCode> newRecoveryCodes() {
    final reader = kitCall(op: _Op.newRecoveryCodes, write: (arguments) => arguments.u64(_handle));
    final codes = reader.texts();
    final digests = reader.texts();
    return [
      for (var index = 0; index < codes.length; index++) MfaRecoveryCode(code: codes[index], digest: digests[index]),
    ];
  }

  /// The digest of the recovery code [code] as typed, in upper or lower
  /// case, with spaces or dashes, or null when it is not one.
  String? recoveryCodeDigest(String code) => kitCall(
    op: _Op.recoveryCodeDigest,
    write: (arguments) => arguments
      ..u64(_handle)
      ..text(code),
  ).optionalText();
}
