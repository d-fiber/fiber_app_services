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
  /// `CACHE_ENCODE`.
  static const int encode = 0x1601;

  /// `CACHE_DECODE`.
  static const int decode = 0x1602;

  /// `CACHE_SERVED`.
  static const int served = 0x1603;

  /// `CACHE_REFRESHES`.
  static const int refreshes = 0x1604;
}

/// An entry of the cache as its store holds it, whose text the kit writes
/// the same for every binding: every instance reads the entries another
/// one wrote.
///
/// The value travels as its JSON, written by the host and copied as it is,
/// so that its keys keep their order.
///
/// ```dart
/// final text = CacheText(
///   valueJson: '[1,2]',
///   expiresAt: DateTime.utc(2026, 10, 22),
///   cost: const Duration(milliseconds: 3),
///   generation: '0',
/// ).encode(); // {"v":[1,2],"e":1792627200000,"c":3000,"g":"0"}
/// ```
final class CacheText {
  /// The value, as JSON.
  final String valueJson;

  /// When the entry expires, kept to the millisecond.
  final DateTime expiresAt;

  /// How long the value took to compute, kept to the microsecond.
  final Duration cost;

  /// The generation of its namespace it was written in.
  final String generation;

  /// The entry of [valueJson], expiring at [expiresAt], computed in
  /// [cost], of [generation].
  const CacheText({
    required this.valueJson,
    required this.expiresAt,
    required this.cost,
    required this.generation,
  });

  /// The entry [text] holds, or null for a text that is not one: not JSON,
  /// not an object, or without a whole `e` and `c` and a text `g`.
  static CacheText? decode(String text) {
    final answer = kitCall(op: _Op.decode, write: (arguments) => arguments.text(text));
    if (!answer.boolean()) return null;
    return CacheText(
      valueJson: answer.text(),
      expiresAt: DateTime.fromMillisecondsSinceEpoch(answer.i64(), isUtc: true),
      cost: Duration(microseconds: answer.i64()),
      generation: answer.text(),
    );
  }

  /// The text the store holds.
  String encode() => kitCall(
    op: _Op.encode,
    write: (arguments) => arguments
      ..text(valueJson)
      ..i64(expiresAt.millisecondsSinceEpoch)
      ..i64(cost.inMicroseconds)
      ..text(generation),
  ).text();
}

/// Until when a read at [now] serves an entry of [generation] expiring at
/// [expiresAt], under a time to live of [ttl] in a namespace of generation
/// [current]: null when it has expired or belongs to another generation,
/// its expiry otherwise, brought down to `now + ttl` when it lives more
/// than a tenth past that.
///
/// ```dart
/// cacheServedUntil(expiresAt: expiresAt, now: now, ttl: ttl, generation: 'g', current: 'h'); // null
/// ```
DateTime? cacheServedUntil({
  required DateTime expiresAt,
  required DateTime now,
  required Duration ttl,
  required String generation,
  required String? current,
}) {
  final answer = kitCall(
    op: _Op.served,
    write: (arguments) => arguments
      ..i64(expiresAt.microsecondsSinceEpoch)
      ..i64(now.microsecondsSinceEpoch)
      ..i64(ttl.inMicroseconds)
      ..text(generation)
      ..optionalText(current),
  );
  if (!answer.boolean()) return null;
  return DateTime.fromMicrosecondsSinceEpoch(answer.i64(), isUtc: true);
}

/// Whether a read at [now] computes the value again before the entry
/// expires at [expiresAt], the value having cost [cost]: a head start of
/// `cost * beta * -ln(roll)`, `roll` drawn in (0, 1], or [draw] when given.
///
/// A slow value is computed early more often, and the closer its expiry
/// the likelier, so a busy key is computed again by one reader rather than
/// by every reader at once. A [beta] of zero or less, or a [cost] of zero,
/// never computes early.
///
/// ```dart
/// cacheRefreshesEarly(now: now, expiresAt: now, cost: Duration.zero, beta: 1); // false
/// ```
bool cacheRefreshesEarly({
  required DateTime now,
  required DateTime expiresAt,
  required Duration cost,
  required double beta,
  double? draw,
}) => kitCall(
  op: _Op.refreshes,
  write: (arguments) {
    arguments
      ..i64(now.microsecondsSinceEpoch)
      ..i64(expiresAt.microsecondsSinceEpoch)
      ..i64(cost.inMicroseconds)
      ..f64(beta)
      ..u8(draw == null ? 0 : 1);
    if (draw != null) arguments.f64(draw);
  },
).boolean();
