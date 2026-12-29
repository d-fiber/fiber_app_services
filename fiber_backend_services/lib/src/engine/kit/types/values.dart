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
  /// `IDENTIFIER_NEXT`.
  static const int identifierNext = 0x1C01;

  /// `IDENTIFIER_TIME`.
  static const int identifierTime = 0x1C02;

  /// `BACKOFF_AFTER`.
  static const int backoffAfter = 0x1C10;

  /// `BACKOFF_SPREAD`.
  static const int backoffSpread = 0x1C11;

  /// `WHOLE_NUMBER`.
  static const int wholeNumber = 0x1C20;

  /// `SAME_SECRET`.
  static const int sameSecret = 0x1C30;
}

/// A new identifier of a row, a UUID of version 7 made at [millis],
/// milliseconds since the Unix epoch, in lower case.
///
/// It starts with the millisecond it was made, so rows written one after
/// the other sort in that order; its 74 random bits keep two instances from
/// ever making the same.
///
/// ```dart
/// identifierNext(DateTime.now().millisecondsSinceEpoch);
/// // 0192f3a4-5b6c-7d8e-9f01-23456789abcd
/// ```
String identifierNext(int millis) => kitCall(
  op: _Op.identifierNext,
  write: (arguments) => arguments.i64(millis),
).text();

/// The millisecond the identifier [text] was made at, or null when [text]
/// is not an identifier of version 7 in lower case.
///
/// ```dart
/// identifierTime('0190a1b2-c3d4-7e5f-8a6b-7c8d9e0f1a2b'); // 1719342318548
/// identifierTime('not an identifier'); // null
/// ```
int? identifierTime(String text) {
  final answer = kitCall(
    op: _Op.identifierTime,
    write: (arguments) => arguments.text(text),
  );
  return answer.boolean() ? answer.i64() : null;
}

/// The wait after [failures] failures in a row, in the unit of [first] and
/// [max]: [first] after the first, twice as long after each next one, at
/// most [max].
///
/// ```dart
/// backoffAfter(first: 1000, max: 30000, failures: 3); // 4000
/// ```
int backoffAfter({required int first, required int max, required int failures}) => kitCall(
  op: _Op.backoffAfter,
  write: (arguments) => arguments
    ..i64(first)
    ..i64(max)
    ..i64(failures),
).i64();

/// [wait] less a random part of up to half of it, so that instances that
/// failed together spread their tries.
///
/// ```dart
/// backoffSpread(8000); // between 4000 and 8000
/// ```
int backoffSpread(int wait) => kitCall(op: _Op.backoffSpread, write: (arguments) => arguments.i64(wait)).i64();

/// The whole number [text] writes, read as `int.tryParse` reads it, or
/// null: white space around it, a sign, and decimal or `0x` hexadecimal
/// digits that fit in 64 bits.
///
/// ```dart
/// wholeNumber(' +02 '); // 2
/// wholeNumber('1e3'); // null
/// ```
int? wholeNumber(String text) {
  final answer = kitCall(
    op: _Op.wholeNumber,
    write: (arguments) => arguments.text(text),
  );
  return answer.boolean() ? answer.i64() : null;
}

/// Whether [presented] is the secret [secret], compared in a time that
/// does not tell an attacker how much of a guess was right; false when
/// [secret] is empty, so that a secret left unset never matches.
///
/// ```dart
/// isSameSecret(secret: 's3cret', presented: 's3cret'); // true
/// isSameSecret(secret: '', presented: ''); // false
/// ```
bool isSameSecret({required String secret, required String presented}) => kitCall(
  op: _Op.sameSecret,
  write: (arguments) => arguments
    ..text(secret)
    ..text(presented),
).boolean();
