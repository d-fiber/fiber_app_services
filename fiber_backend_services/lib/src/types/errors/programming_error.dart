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

/// A mistake in what someone wrote, fixed by editing code or configuration.
///
/// The message is everything: it says what is wrong and what to write
/// instead, for the developer reading a terminal. Subclasses exist so that a
/// caller can tell the families apart, never to carry more data.
abstract base class ProgrammingError extends Error {
  /// What is wrong, and what to write instead.
  final String message;

  /// An error whose whole explanation is [message].
  ProgrammingError(this.message);

  @override
  String toString() => message;
}

/// Two declarations under a name that must be unique.
final class DuplicateDeclarationError extends ProgrammingError {
  /// An error for a second [kind] declared under [name].
  DuplicateDeclarationError({required String kind, required String name})
    : super('A $kind named "$name" is already declared. Names are unique.');
}

/// A value read from the environment that cannot be used.
///
/// It never quotes the value it was given, which may be a secret.
final class ConfigurationError extends ProgrammingError {
  /// An error for a required [variable] that is not set.
  ConfigurationError.missing(String variable)
    : super(
        'The environment variable $variable is required. Set it in '
        '.env with scribe dev, or in the environment of the process.',
      );

  /// An error for a [variable] whose value is not [expected].
  ConfigurationError.invalid({required String variable, required String expected})
    : super('The environment variable $variable must be $expected.');

  /// The error of a sealed value of [variable] for [environment] that the
  /// key of that environment does not open: sealed with another key, for
  /// another variable or environment, or altered. The value is never
  /// quoted, only where it was meant to go.
  ConfigurationError.unsealed({required String variable, required String environment})
    : super(
        'The sealed value of $variable for the environment $environment '
        'does not open with ${privateKeyVariable(environment)}: it was '
        'sealed with another key, for another variable or environment, or '
        'altered.',
      );

  /// An error for an address in [variable] whose scheme no driver reads,
  /// where [accepted] lists the schemes that would be read.
  ///
  /// The message names the schemes that work and never the one it was
  /// given: an address written without its scheme, such as
  /// `admin:s3cret@db/main`, reads its user or its password as the scheme.
  ///
  /// ```dart
  /// ConfigurationError.unsupportedScheme(variable: 'MAIL_URL', accepted: 'smtp:// or smtps://');
  /// ```
  ConfigurationError.unsupportedScheme({required String variable, required String accepted})
    : super(
        'The environment variable $variable must start with $accepted. '
        'The scheme it starts with is not quoted, since an address that '
        'lost its scheme starts with its credentials.',
      );

  /// The variable that holds the private key of [environment], such as
  /// `SCRIBE_PRIVATE_KEY_PRODUCTION`.
  static String privateKeyVariable(String environment) => 'SCRIBE_PRIVATE_KEY_${environment.toUpperCase()}';
}
