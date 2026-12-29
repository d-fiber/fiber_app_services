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
  /// `REDACT_TEXT`.
  static const int text = 0x0A01;

  /// `REDACT_IS_SENSITIVE_KEY`.
  static const int isSensitiveKey = 0x0A02;
}

/// What the kit replaces a masked value with, `engine_kit::redaction::MASK`.
const String redactionMask = '[redacted]';

/// A copy of [text] where every credential it quotes is replaced with
/// [redactionMask], as every runtime of scribe masks it.
///
/// The user information of a URL (`scheme://user:password@`), the
/// credential after `Bearer` or `Basic`, and the value after a name that
/// [isSensitiveKey] catches, followed by `=` or `:`, are masked; the rest
/// of the text is kept, so a log line still says what failed. A value
/// after `=` runs to a space, `&`, `;` or `,`; a value after `:` runs to
/// the end of the line, `,`, `;` or `}`; a quoted value runs to its
/// closing quote. A lone surrogate, which UTF-8 cannot carry, comes back
/// as U+FFFD.
///
/// ```dart
/// redactText('GET /x?token=abc&page=2'); // GET /x?token=[redacted]&page=2
/// redactText('postgres://app:hunter2@db/x'); // postgres://[redacted]@db/x
/// ```
String redactText(String text) => kitCall(op: _Op.text, write: (arguments) => arguments.text(text)).text();

/// Whether a field named [key] may hold a secret.
///
/// The comparison ignores case, dashes and underscores; a long word such as
/// `token` or `password` counts anywhere in the key, a short one such as
/// `key` or `auth` only as the whole key.
///
/// ```dart
/// isSensitiveKey('X-Api-Key'); // true
/// isSensitiveKey('cache_key_count'); // false
/// ```
bool isSensitiveKey(String key) => kitCall(op: _Op.isSensitiveKey, write: (arguments) => arguments.text(key)).boolean();
