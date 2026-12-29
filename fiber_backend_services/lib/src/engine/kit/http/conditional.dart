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

import 'dart:typed_data';

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';

/// The operation of a conditional read, by its number in the contract.
abstract final class _Op {
  /// `CONDITIONAL_READ`.
  static const int read = 0x3001;

  /// `CONDITIONAL_KEPT_HEADERS`.
  static const int kept = 0x3002;
}

/// The tag of the body of a read, and whether the request that asked for
/// it already holds that body, so that it is answered `304` without one.
///
/// ```dart
/// final read = conditionalRead(body: bytes, presented: request.headers['if-none-match']);
/// if (read.isHeld) return Response(statusCode: 304, headers: {'etag': read.tag});
/// ```
final class ConditionalRead {
  /// The `ETag` of the answer: the one the endpoint set, or the SHA-256 of
  /// the body in lowercase hex, between quotes, the same on every instance.
  final String tag;

  /// Whether the `If-None-Match` of the request holds the body: one entry
  /// of its list, trimmed, is `*`, or [tag] once the `W/` of either is
  /// left out.
  final bool isHeld;

  /// A read tagged [tag], held by the request when [isHeld].
  const ConditionalRead({required this.tag, required this.isHeld});
}

/// The headers of a `200`, in lowercase, that a `304` answered in its place
/// carries too, beside the `ETag` (RFC 9110, section 15.4.5): read from the
/// kit once.
///
/// ```dart
/// final kept = {for (final name in notModifiedHeaders) if (headers[name] case final value?) name: value};
/// ```
final List<String> notModifiedHeaders = List.unmodifiable(kitCall(op: _Op.kept, write: (_) {}).texts());

/// The tag of [body] and whether [presented], the `If-None-Match` of the
/// request with its repeated values joined by `,`, holds it, in one call
/// of the kit. When the endpoint set its own `ETag`, [own], that tag wins:
/// it is answered and matched, and [body] is not hashed, so it can be
/// empty.
///
/// A tag in another case, a `w/` in lowercase or a tag without its quotes
/// holds nothing; no header holds nothing.
///
/// ```dart
/// final read = conditionalRead(body: utf8.encode('{}'), presented: '*');
/// read.isHeld; // true
/// ```
ConditionalRead conditionalRead({required Uint8List body, String? presented, String? own}) {
  final answer = kitCall(
    op: _Op.read,
    write: (arguments) => arguments
      ..bytes(body)
      ..optionalText(presented)
      ..optionalText(own),
  );
  return ConditionalRead(tag: answer.text(), isHeld: answer.boolean());
}
