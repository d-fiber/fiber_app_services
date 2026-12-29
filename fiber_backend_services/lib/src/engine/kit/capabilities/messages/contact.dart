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
  /// `CONTACT_EMAIL`.
  static const int email = 0x0C06;

  /// `CONTACT_PHONE`.
  static const int phone = 0x0C07;

  /// `CONTACT_MASK_PHONE`.
  static const int maskPhone = 0x0C08;
}

/// [raw] trimmed and in lower case when it reads as an email address the
/// mail can send to, or null: one `@` after 1 to 64 characters, a domain
/// of labels of letters, digits and dashes, no white space, at most 254
/// characters, so that a code or a link sent to it never fails when the
/// mail is built.
///
/// ```dart
/// normalizeContactEmail(' Ada@Example.com '); // ada@example.com
/// normalizeContactEmail('ada@localhost'); // null
/// normalizeContactEmail('ada@example.com.'); // null
/// ```
String? normalizeContactEmail(String raw) =>
    kitCall(op: _Op.email, write: (arguments) => arguments.text(raw)).optionalText();

/// The number [raw] spells in the form E.164, `+` then 7 to 15 digits,
/// once spaces, dots, dashes and parentheses are dropped, or null.
///
/// ```dart
/// normalizeContactPhone('+33 6 12 34 56 78'); // +33612345678
/// normalizeContactPhone('06 12 34 56 78'); // null
/// ```
String? normalizeContactPhone(String raw) =>
    kitCall(op: _Op.phone, write: (arguments) => arguments.text(raw)).optionalText();

/// [phone] with all but its first three and last two characters replaced
/// by `*`, or every character when it has six or fewer.
///
/// ```dart
/// maskContactPhone('+33612345678'); // +33*******78
/// ```
String maskContactPhone(String phone) => kitCall(op: _Op.maskPhone, write: (arguments) => arguments.text(phone)).text();
