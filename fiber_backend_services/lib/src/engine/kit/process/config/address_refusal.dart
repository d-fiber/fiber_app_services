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
import 'package:meta/meta.dart';

/// An address of a service the engine refuses, reported against the
/// variable it comes from: the one refusal of every address a project
/// sets, the database, Valkey, the mail, the SMS, the queue or the bucket.
///
/// The host turns it into its own error, with the same words in every
/// language; it never quotes the address, which may hold a password.
///
/// ```dart
/// try {
///   readMailAddress('smtps://h?tls=none');
/// } on AddressRefusal catch (refusal) {
///   refusal.expected; // tls=none only after smtp://
/// }
/// ```
final class AddressRefusal implements Exception {
  /// The variable the address comes from, or the one a setting beside it
  /// comes from, such as `DATABASE_CA_CERT`.
  final String variable;

  /// What the variable must be, a phrase that follows `must be`; for an
  /// unknown scheme, the schemes that would be read, as in
  /// `smtp:// or smtps://`.
  final String expected;

  /// Whether the address starts with a scheme no driver reads.
  final bool unsupportedScheme;

  /// Whether [variable] is not set while it must be; [expected] is then
  /// empty.
  final bool isMissing;

  /// The refusal of [variable], which must be [expected].
  const AddressRefusal({
    required this.variable,
    required this.expected,
    required this.unsupportedScheme,
    this.isMissing = false,
  });

  /// The refusal of [variable], which must be set while another setting
  /// needs it, as `DATABASE_DIRECT_URL` behind a pooler in transaction
  /// mode.
  const AddressRefusal.missing(this.variable) : expected = '', unsupportedScheme = false, isMissing = true;

  /// The refusal an operation answered with [kind], 1 for an address
  /// that is not what it must be, 2 for an unknown scheme and 3 for a
  /// variable that must be set, its variable and its phrase read from
  /// [answer].
  @internal
  factory AddressRefusal.read({required KitReader answer, required int kind}) => kind == 3
      ? AddressRefusal.missing(answer.text())
      : AddressRefusal(
          variable: answer.text(),
          expected: answer.text(),
          unsupportedScheme: kind == 2,
        );

  @override
  String toString() => isMissing
      ? 'AddressRefusal: $variable is required'
      : unsupportedScheme
      ? 'AddressRefusal: $variable must start with $expected'
      : 'AddressRefusal: $variable must be $expected';
}
