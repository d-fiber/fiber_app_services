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
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';

/// The operations of `engine_kit::op` this file calls.
abstract final class _Op {
  /// `RATE_BUCKETS`.
  static const int buckets = 0x0F01;

  /// `RATE_HIT`.
  static const int hit = 0x0F02;

  /// `RATE_PEEK`.
  static const int peek = 0x0F03;

  /// `RATE_REFUND`.
  static const int refund = 0x0F04;

  /// `RATE_CLEAR`.
  static const int clear = 0x0F05;

  /// `RATE_ADDRESS_BUCKET`.
  static const int addressBucket = 0x0F06;
}

/// The bucket a limit counts the calls of the network address [address]
/// on: an IPv4 address alone, an IPv6 address by its network of 64 bits,
/// an IPv4 address mapped into IPv6 as the address it carries, and
/// `ip:unknown` when there is none or it is not an address.
///
/// Counting an IPv6 client by its network keeps it from stepping around a
/// limit by changing the last half of its address, which it owns whole.
///
/// ```dart
/// rateAddressBucket('203.0.113.7'); // ip:203.0.113.7
/// rateAddressBucket('2001:db8:1:2:3:4:5:6'); // ip:2001:db8:1:2::/64
/// rateAddressBucket(null); // ip:unknown
/// ```
String rateAddressBucket(String? address) => kitCall(
  op: _Op.addressBucket,
  write: (arguments) => arguments.optionalText(address),
).text();

/// A rate limit as [RateBuckets] counts it: a burst of [limit] calls,
/// refilled over [window], and a block of [penalty] that doubles at each
/// repeat offence within [strikeMemory], up to [maxPenalty].
///
/// ```dart
/// const rule = RateRule(
///   limit: 30,
///   window: Duration(minutes: 1),
///   penalty: Duration(minutes: 1),
///   maxPenalty: Duration(days: 1),
///   strikeMemory: Duration(hours: 24),
/// );
/// ```
final class RateRule {
  /// How many calls may come in a burst, at least one.
  final int limit;

  /// The time the whole allowance takes to come back.
  final Duration window;

  /// How long the first block lasts, before any doubling.
  final Duration penalty;

  /// The longest a block may last.
  final Duration maxPenalty;

  /// How long a block counts against the next one, for the doubling.
  final Duration strikeMemory;

  /// The rule of [limit] calls over [window], blocking for [penalty] up to
  /// [maxPenalty], strikes remembered over [strikeMemory].
  const RateRule({
    required this.limit,
    required this.window,
    required this.penalty,
    required this.maxPenalty,
    required this.strikeMemory,
  });
}

/// What [RateBuckets] answers for one call.
sealed class RateVerdict {
  /// A verdict.
  const RateVerdict();
}

/// A call inside its limit.
final class RateAllowed extends RateVerdict {
  /// How many calls the caller may still make in this burst.
  final int remaining;

  /// A call leaving [remaining] calls in the burst.
  const RateAllowed(this.remaining);
}

/// A call over its limit, or made while its bucket is blocked.
final class RateLimited extends RateVerdict {
  /// How long the caller waits before calling again.
  final Duration retryAfter;

  /// A call refused for [retryAfter].
  const RateLimited(this.retryAfter);
}

/// The buckets of the rate limits of this binding, counted in memory by
/// the Generic Cell Rate Algorithm of the kit.
///
/// A server counts its limits on a shared store; while that store is out
/// of reach, a limit that lets calls through still has to bound them, and
/// each instance counts here instead, with the arithmetic of the shared
/// store, so that a limit decides the same while the store is out of
/// reach. Each key is one bucket, named after its
/// limit and its caller. At most [capacity] buckets are remembered, the
/// least recently counted forgotten first, so a flood of distinct callers
/// cannot grow them.
///
/// The clock is the caller's, a monotonic one in microseconds, which a
/// test fixes. The buckets stay in the kit, released once this object is
/// collected.
///
/// ```dart
/// final buckets = RateBuckets(10000);
/// final clock = Stopwatch()..start();
/// switch (buckets.hit('login:ip:203.0.113.7', rule, clock.elapsedMicroseconds)) {
///   case RateAllowed(:final remaining):
///     print('$remaining calls left');
///   case RateLimited(:final retryAfter):
///     print('come back in $retryAfter');
/// }
/// ```
final class RateBuckets {
  /// The most buckets remembered at once.
  final int capacity;

  /// The handle of the buckets in the kit.
  final int _handle;

  /// Buckets remembering at most [capacity], at least one.
  RateBuckets(this.capacity)
    : _handle = kitCall(
        op: _Op.buckets,
        write: (arguments) => arguments.u32(capacity),
      ).u64() {
    kitHandles.attach(this, _handle);
  }

  /// Counts one call of the bucket [key] under [rule] at [nowMicros], and
  /// says whether it passes.
  ///
  /// A blocked bucket is refused for the rest of its block without being
  /// counted; a call past the allowance blocks the bucket for the penalty,
  /// doubled at each strike still remembered.
  RateVerdict hit({required String key, required RateRule rule, required int nowMicros}) => _verdict(
    kitCall(
      op: _Op.hit,
      write: (arguments) => arguments
        ..u64(_handle)
        ..text(key)
        ..u32(rule.limit)
        ..i64(rule.window.inMicroseconds)
        ..i64(rule.penalty.inMicroseconds)
        ..i64(rule.maxPenalty.inMicroseconds)
        ..i64(rule.strikeMemory.inMicroseconds)
        ..i64(nowMicros),
    ),
  );

  /// The verdict the next call of the bucket [key] under [rule] would meet
  /// at [nowMicros], without counting it.
  ///
  /// A bucket never counted is allowed its whole limit; one whose allowance
  /// is spent is refused until one call comes back.
  RateVerdict peek({required String key, required RateRule rule, required int nowMicros}) =>
      _verdict(_call(op: _Op.peek, key: key, rule: rule, nowMicros: nowMicros));

  /// Gives back one call counted on the bucket [key] under [rule]; a
  /// bucket never counted, or blocked at [nowMicros], is left as it is.
  void refund({required String key, required RateRule rule, required int nowMicros}) =>
      _call(op: _Op.refund, key: key, rule: rule, nowMicros: nowMicros).end();

  /// Forgets every bucket.
  void clear() => kitCall(op: _Op.clear, write: (arguments) => arguments.u64(_handle)).end();

  /// Runs [op], which reads the bucket [key], the limit and the window of
  /// [rule], and [nowMicros].
  KitReader _call({required int op, required String key, required RateRule rule, required int nowMicros}) => kitCall(
    op: op,
    write: (arguments) => arguments
      ..u64(_handle)
      ..text(key)
      ..u32(rule.limit)
      ..i64(rule.window.inMicroseconds)
      ..i64(nowMicros),
  );

  /// The verdict [reader] holds.
  static RateVerdict _verdict(KitReader reader) => switch (reader.u8()) {
    0 => RateAllowed(reader.u32()),
    _ => RateLimited(Duration(microseconds: reader.i64())),
  };
}
