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
import 'package:fiber_backend_services/src/engine/services/call/mailbox.dart';
import 'package:fiber_backend_services/src/engine/services/clients/valkey/valkey_client.dart';
import 'package:fiber_backend_services/src/engine/services/clients/valkey/valkey_exception.dart';

/// The operations of `engine_services` this file calls.
abstract final class _Op {
  /// `RATE_HIT`.
  static const int hit = 0x1030;

  /// `RATE_PEEK`.
  static const int peek = 0x1031;

  /// `RATE_REFUND`.
  static const int refund = 0x1032;
}

/// What a script answered for a bucket of a rate limit.
final class ValkeyRateVerdict {
  /// Whether the call passes.
  final bool isAllowed;

  /// How many more calls would pass now, after this one.
  final int remaining;

  /// How long the caller waits before a call passes; zero when this one
  /// passed.
  final Duration wait;

  /// The verdict that the call passes when [isAllowed], with [remaining]
  /// calls left, or waits [wait].
  const ValkeyRateVerdict({
    required this.isAllowed,
    required this.remaining,
    required this.wait,
  });
}

/// The rate limits a fleet counts together in a Valkey, through
/// [client]: one call of the services to count, to read or to give back a
/// call of a bucket.
///
/// The key of a bucket, `<prefix>rl:<limit>:<bucket>`, the scripts that
/// count in it and what their reply means are written in Rust once, so
/// every instance counts in the same buckets. A
/// script goes by its digest, and by its text only when Valkey answers
/// `NOSCRIPT`, inside the same call. The host keeps what is its own: the
/// blocks it remembers, the pause after an outage, the count in its own
/// memory meanwhile.
///
/// Each method throws a [ValkeyCommandFailure] when Valkey refuses the
/// script or answers a reply that is not a verdict, a
/// [ValkeyUnavailable] when Valkey cannot be reached, and a [StateError]
/// once the client is closed.
///
/// ```dart
/// final limits = ValkeyRateLimits(client);
/// final verdict = await limits.hit(
///   prefix: client.url.prefix,
///   limitKey: 'sign-in',
///   bucket: '203.0.113.7',
///   limit: 5,
///   window: const Duration(minutes: 1),
///   penalty: const Duration(seconds: 2),
///   maxPenalty: const Duration(minutes: 1),
///   strikeMemory: const Duration(hours: 1),
/// );
/// ```
final class ValkeyRateLimits {
  /// The client the scripts run on.
  final ValkeyClient client;

  /// The rate limits counted through [client].
  const ValkeyRateLimits(this.client);

  /// Counts one call of [bucket] of the limit [limitKey], [limit] calls a
  /// [window], blocked past it for [penalty] doubled at each strike up to
  /// [maxPenalty], the strikes remembered [strikeMemory].
  Future<ValkeyRateVerdict> hit({
    required String prefix,
    required String limitKey,
    required String bucket,
    required int limit,
    required Duration window,
    required Duration penalty,
    required Duration maxPenalty,
    required Duration strikeMemory,
  }) => _ask(
    op: _Op.hit,
    prefix: prefix,
    limitKey: limitKey,
    bucket: bucket,
    numbers: [
      limit,
      window.inMilliseconds,
      penalty.inMilliseconds,
      maxPenalty.inMilliseconds,
      strikeMemory.inMilliseconds,
    ],
  );

  /// Reads whether a call of [bucket] would pass, without counting it.
  Future<ValkeyRateVerdict> peek({
    required String prefix,
    required String limitKey,
    required String bucket,
    required int limit,
    required Duration window,
  }) => _ask(
    op: _Op.peek,
    prefix: prefix,
    limitKey: limitKey,
    bucket: bucket,
    numbers: [
      limit,
      window.inMilliseconds,
    ],
  );

  /// Gives back the last call counted in [bucket]; the verdict always
  /// lets a call through, and says nothing more.
  Future<ValkeyRateVerdict> refund({
    required String prefix,
    required String limitKey,
    required String bucket,
    required int limit,
    required Duration window,
  }) => _ask(
    op: _Op.refund,
    prefix: prefix,
    limitKey: limitKey,
    bucket: bucket,
    numbers: [
      limit,
      window.inMilliseconds,
    ],
  );

  /// The verdict of the operation [op] on the bucket [bucket] of
  /// [limitKey] under [prefix], with [numbers].
  Future<ValkeyRateVerdict> _ask({
    required int op,
    required String prefix,
    required String limitKey,
    required String bucket,
    required List<int> numbers,
  }) async {
    final answer = await ServiceMailbox.call(op, (arguments) {
      arguments
        ..u64(client.handle)
        ..text(prefix)
        ..text(limitKey)
        ..text(bucket);
      for (final number in numbers) {
        arguments.u64(number);
      }
    });
    return _verdict(answer);
  }

  /// The verdict at the head of [answer], or the failure it carries thrown.
  static ValkeyRateVerdict _verdict(KitReader answer) {
    final code = answer.u8();
    if (code != 0) {
      final message = answer.text();
      if (code == 1) throw ValkeyCommandFailure(message);
      if (code == 2) throw ValkeyUnavailable(message);
      throw StateError(message);
    }
    final verdict = ValkeyRateVerdict(
      isAllowed: answer.boolean(),
      remaining: answer.i64(),
      wait: Duration(milliseconds: answer.i64()),
    );
    answer.end();
    return verdict;
  }
}
