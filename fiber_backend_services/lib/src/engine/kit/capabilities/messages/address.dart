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
import 'package:meta/meta.dart';

/// The operations of `engine_kit::op` this file calls.
abstract final class _Op {
  /// `MAIL_ADDRESS_SPLIT`.
  static const int split = 0x0C02;

  /// `MAIL_ADDRESS_PROBLEM`.
  static const int problem = 0x0C03;

  /// `MAIL_DOMAINS_READ`.
  static const int domains = 0x0C04;

  /// `MAIL_DOMAIN_ALLOWED`.
  static const int allowed = 0x0C05;
}

/// A written address cut by [splitMailAddress]: the [email] and the
/// display [name] beside it, if any.
///
/// ```dart
/// final parts = splitMailAddress('Ada <ada@example.com>');
/// parts.email; // ada@example.com
/// parts.name; // Ada
/// ```
@immutable
final class MailAddressParts {
  /// The address, without the white space around it.
  final String email;

  /// The display name, absent when the text gave none.
  final String? name;

  /// The parts [email] and [name] of a written address.
  const MailAddressParts({required this.email, this.name});
}

/// [text] cut into its address and its display name: `Name <address>`
/// gives both, and any other text is the address alone.
///
/// ```dart
/// splitMailAddress('ada@example.com').name; // null
/// ```
MailAddressParts splitMailAddress(String text) {
  final answer = kitCall(op: _Op.split, write: (arguments) => arguments.text(text));
  return MailAddressParts(email: answer.text(), name: answer.optionalText());
}

/// Why [email] with the display name [name] cannot be sent to, or null
/// when it can.
///
/// An address must be plain, `ada@example.com`, at most 254 characters;
/// a name must be 1 to 200 characters without a line break, an angle
/// bracket or a quote, which would let it write another address.
///
/// ```dart
/// mailAddressProblem(email: 'ada@example.com'); // null
/// mailAddressProblem(email: 'ada@localhost'); // The email is not a plain address.
/// ```
String? mailAddressProblem({required String email, String? name}) => kitCall(
  op: _Op.problem,
  write: (arguments) => arguments
    ..text(email)
    ..optionalText(name),
).optionalText();

/// The domains of [entries], trimmed, in lower case and each once, in the
/// order they first come, or null when there is none or one is not a
/// domain name.
///
/// ```dart
/// readMailDomains([' Example.com', 'fiber.dev']); // [example.com, fiber.dev]
/// readMailDomains(['example.com', '']); // null
/// ```
List<String>? readMailDomains(List<String> entries) {
  final answer = kitCall(op: _Op.domains, write: (arguments) => arguments.texts(entries));
  return answer.boolean() ? answer.texts() : null;
}

/// Whether mail to [domain] may go out under the domains [allowed], as
/// [readMailDomains] gives them: the domain is one of them or under one of
/// them, whatever its case.
///
/// ```dart
/// isAllowedMailDomain(domain: 'mail.example.com', allowed: ['example.com']); // true
/// isAllowedMailDomain(domain: 'badexample.com', allowed: ['example.com']); // false
/// ```
bool isAllowedMailDomain({required String domain, required List<String> allowed}) => kitCall(
  op: _Op.allowed,
  write: (arguments) => arguments
    ..text(domain)
    ..texts(allowed),
).boolean();
