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

/// The small rules of `auth` every binding applies the same: the keys of
/// its limiters and the buckets they count on, the page and the fragment of
/// the links its emails carry, and the length of its secrets.
///
/// ```dart
/// authLimitKey(name: 'sign_up_caller', role: 'user'); // auth:user:sign-up:caller
/// authTargetBucket('ada@example.com'); // target:<the SHA-256 of the address>
/// authLink(purpose: 'passwordReset', basePath: '/app', secret: 'id.secret')?.path; // /app/reset-password
/// isAcceptableSecret('x' * 32); // true
/// ```
library;

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';
import 'package:meta/meta.dart';

/// The numbers of the operations of the rules of `auth`.
abstract final class _Op {
  /// The key of a limiter.
  static const int limitKey = 0x2E01;

  /// The bucket of an address or of an account.
  static const int bucket = 0x2E02;

  /// The page of a link.
  static const int linkPage = 0x2E03;

  /// The path and the fragment of a link.
  static const int link = 0x2E04;

  /// Whether a secret is long enough.
  static const int secretAcceptable = 0x2E05;
}

/// The key of the limiter [name] of [role], [name] being the name of its
/// entries in the policy table, or null for a name `auth` does not use.
String? authLimitKey({required String name, required String role}) => kitCall(
  op: _Op.limitKey,
  write: (arguments) => arguments
    ..text(name)
    ..text(role),
).optionalText();

/// The bucket of the account [address] names, by its SHA-256, so that the
/// address never reaches the limiter.
String authTargetBucket(String address) => kitCall(
  op: _Op.bucket,
  write: (arguments) => arguments
    ..u8(0)
    ..text(address),
).text();

/// The bucket of the account [account].
String authAccountBucket(String account) => kitCall(
  op: _Op.bucket,
  write: (arguments) => arguments
    ..u8(1)
    ..text(account),
).text();

/// The page of the application that spends a token of [purpose], or null
/// for a token sent as a code.
String? authLinkPage(String purpose) =>
    kitCall(op: _Op.linkPage, write: (arguments) => arguments.text(purpose)).optionalText();

/// The path and the fragment of a link, which the host puts in the address
/// of the application.
@immutable
final class AuthLink {
  /// The path of the page, under the path of the application.
  final String path;

  /// The fragment, `token=` and the secret.
  final String fragment;

  /// The link to [path], carrying its token in [fragment].
  const AuthLink({required this.path, required this.fragment});
}

/// The link of [purpose] that carries [secret], under [basePath], the path
/// of the address of the application, or null for a token sent as a code.
AuthLink? authLink({required String purpose, required String basePath, required String secret}) {
  final answer = kitCall(
    op: _Op.link,
    write: (arguments) => arguments
      ..text(purpose)
      ..text(basePath)
      ..text(secret),
  );
  return answer.boolean() ? AuthLink(path: answer.text(), fragment: answer.text()) : null;
}

/// Whether [secret] is long enough to key the tokens of `auth`: 32 UTF-16
/// code units at least.
bool isAcceptableSecret(String secret) =>
    kitCall(op: _Op.secretAcceptable, write: (arguments) => arguments.text(secret)).boolean();
