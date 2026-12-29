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
  /// `PASSWORD_HASH`.
  static const int hash = 0x0201;

  /// `PASSWORD_VERIFY`.
  static const int verify = 0x0202;

  /// `PASSWORD_NEEDS_REHASH`.
  static const int needsRehash = 0x0203;

  /// `PASSWORD_BREACH_RANGE`.
  static const int breachRange = 0x0204;

  /// `PASSWORD_BREACH_LISTED`.
  static const int breachListed = 0x0205;
}

/// The PHC string of [password] hashed with Argon2id over [memoryKib]
/// kibibytes and [iterations] passes, one lane and a random salt of 16
/// bytes: `$argon2id$v=19$m=...,t=...,p=1$salt$hash`.
///
/// It takes tens of milliseconds and blocks the calling isolate the whole
/// time, so a server calls it from an isolate of its own.
///
/// Throws a [KitFailure] of kind setting for parameters Argon2 refuses,
/// such as fewer than 8 KiB of memory.
///
/// ```dart
/// final stored = await Isolate.run(
///   () => hashPassword('a long password', memoryKib: 19456, iterations: 2),
/// );
/// ```
String hashPassword(
  String password, {
  required int memoryKib,
  required int iterations,
}) => kitCall(
  op: _Op.hash,
  write: (arguments) => arguments
    ..u32(memoryKib)
    ..u32(iterations)
    ..text(password),
).text();

/// Whether [password] is the one [encoded], a PHC string of Argon2id, was
/// made from.
///
/// The derived bytes are compared in constant time, and a malformed
/// [encoded] answers false. It blocks as long as [hashPassword].
bool verifyPassword({required String password, required String encoded}) => kitCall(
  op: _Op.verify,
  write: (arguments) => arguments
    ..text(password)
    ..text(encoded),
).boolean();

/// Whether [encoded] was made with parameters other than [memoryKib] and
/// [iterations], or is not a PHC string the kit reads.
///
/// ```dart
/// passwordNeedsRehash(encoded: stored, memoryKib: 19456, iterations: 2); // false
/// ```
bool passwordNeedsRehash({
  required String encoded,
  required int memoryKib,
  required int iterations,
}) => kitCall(
  op: _Op.needsRehash,
  write: (arguments) => arguments
    ..text(encoded)
    ..u32(memoryKib)
    ..u32(iterations),
).boolean();

/// The range of a password Have I Been Pwned is asked by, without the
/// password ever leaving the server (k-anonymity).
///
/// The service is asked for [prefix], the first five hexadecimal digits of
/// the SHA-1 of the password, and answers every leaked suffix of that
/// range; [isBreachListed] looks [suffix] up in that answer.
///
/// ```dart
/// final range = BreachRange.of('password1');
/// range.prefix; // 'E38AD'
/// ```
final class BreachRange {
  /// The first five digits, which the service is asked by.
  final String prefix;

  /// The other 35 digits, which stay on the server.
  final String suffix;

  /// The range of [password], its SHA-1 in UTF-8, in upper-case hexadecimal.
  factory BreachRange.of(String password) {
    final answer = kitCall(op: _Op.breachRange, write: (arguments) => arguments.text(password));
    return BreachRange._(prefix: answer.text(), suffix: answer.text());
  }

  /// A range of [prefix] and [suffix].
  const BreachRange._({required this.prefix, required this.suffix});
}

/// Whether [answer], the range Have I Been Pwned answered, lists [suffix]
/// with a count above zero.
///
/// The first line whose text before its first colon is [suffix] decides; a
/// count that does not read as a whole number counts as zero, as the
/// padding lines the service adds do.
///
/// ```dart
/// isBreachListed('...:0\r\nE214...:12', suffix: range.suffix);
/// ```
bool isBreachListed(String answer, {required String suffix}) => kitCall(
  op: _Op.breachListed,
  write: (arguments) => arguments
    ..text(suffix)
    ..text(answer),
).boolean();
