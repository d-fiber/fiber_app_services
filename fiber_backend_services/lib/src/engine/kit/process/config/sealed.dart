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
  /// `SEALED_GENERATE`.
  static const int generate = 0x1B01;

  /// `SEALED_SEAL`.
  static const int seal = 0x1B02;

  /// `SEALED_OPEN`.
  static const int open = 0x1B03;
}

/// The key pair of an environment of a project, each key 32 bytes in
/// base64url without padding, 43 characters.
///
/// The [publicKey] goes into `scribe.xml` and seals; the
/// [privateKey] goes into `.env.keys` or `SCRIBE_PRIVATE_KEY_<ENV>` and
/// opens, never into the database.
final class SealedKeyPair {
  /// The private key, which opens.
  final String privateKey;

  /// The public key, which seals.
  final String publicKey;

  /// The pair of [privateKey] and [publicKey].
  const SealedKeyPair({required this.privateKey, required this.publicKey});
}

/// A new key pair for an environment, drawn by the kit from the random
/// source of the system.
///
/// ```dart
/// final keys = generateSealedKeys();
/// keys.publicKey.length; // 43
/// ```
SealedKeyPair generateSealedKeys() {
  final answer = kitCall(op: _Op.generate, write: (_) {});
  return SealedKeyPair(privateKey: answer.text(), publicKey: answer.text());
}

/// [value] of the variable [variable], sealed for [environment] with its
/// [publicKey] in the format `scribe:v1`, which the command `scribe` writes
/// and a server opens.
///
/// Each seal draws its own key and nonce, so the same value sealed twice
/// gives two texts. Throws a [KitFailure] of kind setting when [publicKey]
/// is not 32 bytes in base64url without padding.
///
/// ```dart
/// final sealed = sealValue(value: '8080', variable: 'PORT',
///     environment: 'production', publicKey: keys.publicKey);
/// sealed.startsWith('scribe:v1:'); // true
/// ```
String sealValue({
  required String value,
  required String variable,
  required String environment,
  required String publicKey,
}) => kitCall(
  op: _Op.seal,
  write: (arguments) => arguments
    ..text(value)
    ..text(variable)
    ..text(environment)
    ..text(publicKey),
).text();

/// The value [sealed] holds for [variable] in [environment], opened with
/// its [privateKey], or null when it does not open: another prefix, an
/// unreadable text, or a value sealed for another variable, environment or
/// key.
///
/// The caller names the variable and the environment of a null, never the
/// value. Throws a [KitFailure] of kind setting when [privateKey] is not
/// 32 bytes in base64url without padding.
///
/// ```dart
/// readSealedValue(sealed: sealed, variable: 'PORT',
///     environment: 'production', privateKey: keys.privateKey); // 8080
/// ```
String? readSealedValue({
  required String sealed,
  required String variable,
  required String environment,
  required String privateKey,
}) {
  final answer = kitCall(
    op: _Op.open,
    write: (arguments) => arguments
      ..text(sealed)
      ..text(variable)
      ..text(environment)
      ..text(privateKey),
  );
  return answer.boolean() ? answer.text() : null;
}
