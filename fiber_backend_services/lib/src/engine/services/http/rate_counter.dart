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
import 'package:fiber_backend_services/src/engine/services/call/mailbox.dart';
import 'package:fiber_backend_services/src/engine/services/clients/valkey/valkey_client.dart';

/// The operations of `engine_services` this file calls.
abstract final class _Op {
  /// `RATE_COUNTER_INITIALIZE`.
  static const int initialize = 0x1033;

  /// `RATE_COUNTER_HIT`.
  static const int hit = 0x1034;

  /// `RATE_COUNTER_PEEK`.
  static const int peek = 0x1035;

  /// `RATE_COUNTER_REFUND`.
  static const int refund = 0x1036;

  /// `RATE_COUNTER_COUNTS`.
  static const int counts = 0x1037;

  /// `RATE_COUNTER_CLEAR`.
  static const int clear = 0x1038;

  /// `RATE_RULE_CHECK`.
  static const int check = 0x1039;
}

/// A rule of a rate limit, as a [RateCounter] counts it.
///
/// ```dart
/// const rule = CountedRule(
///   key: 'sign-in',
///   limit: 5,
///   window: Duration(minutes: 1),
///   penalty: Duration(minutes: 1),
///   maxPenalty: Duration(days: 1),
///   strikeMemory: Duration(hours: 24),
///   failOpen: true,
/// );
/// ```
final class CountedRule {
  /// The name of the limit, which keeps its buckets apart.
  final String key;

  /// The calls a window allows.
  final int limit;

  /// The window the calls are counted over.
  final Duration window;

  /// The first block of a bucket over its limit.
  final Duration penalty;

  /// The longest block.
  final Duration maxPenalty;

  /// How long an offence counts toward a doubled block.
  final Duration strikeMemory;

  /// Whether the rule counts in memory while Valkey cannot, rather than
  /// refusing the call.
  final bool isFailOpen;

  /// The rule [key], allowing [limit] calls a [window], blocking for
  /// [penalty] past it, doubled at each repeat within [strikeMemory] up to
  /// [maxPenalty], and counting in memory while Valkey cannot when
  /// [isFailOpen].
  const CountedRule({
    required this.key,
    required this.limit,
    required this.window,
    required this.penalty,
    required this.maxPenalty,
    required this.strikeMemory,
    required this.isFailOpen,
  });

  /// The [ArgumentError] of a rule that cannot count, or null.
  ///
  /// A rule allows one call at least, has a window and a penalty of a
  /// millisecond at least, a longest block no shorter than its penalty,
  /// and a strike memory of zero or more.
  ArgumentError? get refusal {
    final answer = kitCall(op: _Op.check, write: writeCountedRule(this));
    final refused = answer.u8() == 1 ? readCountedRefusal(answer) : null;
    answer.end();
    return refused;
  }
}

/// What a [RateCounter] decided for one call.
sealed class RateCount {
  /// A decision.
  const RateCount();
}

/// The call goes on, with [remaining] calls left in the window.
final class RateCountAllowed extends RateCount {
  /// The calls the window still allows.
  final int remaining;

  /// A call allowed with [remaining] calls left.
  const RateCountAllowed(this.remaining);
}

/// The caller is over its limit until [wait] has passed.
final class RateCountLimited extends RateCount {
  /// How long the caller waits before another call.
  final Duration wait;

  /// A call refused for [wait].
  const RateCountLimited(this.wait);
}

/// The counter cannot count the call of a rule that fails closed; the
/// caller may try again after [wait].
final class RateCountUnavailable extends RateCount {
  /// How long the caller waits before another try.
  final Duration wait;

  /// A call that cannot be counted, to try again after [wait].
  const RateCountUnavailable(this.wait);
}

/// A change of the reach of Valkey a [RateCounter] saw, for the log.
sealed class RateEvent {
  /// An event.
  const RateEvent();
}

/// Valkey stopped answering, for [reason]; the counter counts in its own
/// memory meanwhile.
final class RateOutage extends RateEvent {
  /// Why the call to Valkey failed.
  final String reason;

  /// An outage for [reason].
  const RateOutage(this.reason);
}

/// Valkey answers again.
final class RateRecovered extends RateEvent {
  /// The end of an outage.
  const RateRecovered();
}

/// The counter of the rate limits of a host, in the engine.
///
/// It counts in the memory of the process ([RateCounter.local]), call by
/// call for a test that reads the counts back ([RateCounter.memory]), or
/// on Valkey, so that a fleet agrees ([RateCounter.valkey]). On Valkey,
/// the engine remembers the blocks it answered, leaves it alone for a
/// second after a failed call, then lets a single call probe it; until
/// then a rule that fails open counts in memory and a rule that fails
/// closed is refused as [RateCountUnavailable]. Each change it sees goes
/// to [onEvent].
///
/// ```dart
/// final counter = RateCounter.valkey(client: client, onEvent: print);
/// if (await counter.hit(rule, 'ip:203.0.113.7') case RateCountLimited(:final wait)) {
///   print('blocked for $wait');
/// }
/// ```
final class RateCounter {
  /// Where the changes of the reach of Valkey go.
  final void Function(RateEvent event)? onEvent;

  /// The handle of the counter in the engine.
  final int _handle;

  /// A counter in the memory of the process.
  RateCounter.local({this.onEvent}) : _handle = _initialize(place: 0, client: 0, prefix: '') {
    kitHandles.attach(this, _handle);
  }

  /// A counter that counts each call plainly, for a test that reads
  /// [counts] back.
  RateCounter.memory({this.onEvent}) : _handle = _initialize(place: 1, client: 0, prefix: '') {
    kitHandles.attach(this, _handle);
  }

  /// A counter on Valkey through [client], its keys under the prefix of
  /// the address of [client].
  RateCounter.valkey({required ValkeyClient client, this.onEvent})
    : _handle = _initialize(place: 2, client: client.handle, prefix: client.url.prefix) {
    kitHandles.attach(this, _handle);
  }

  /// The handle of the counter, for the admission of a call.
  int get handle => _handle;

  /// Counts a call of [bucket] under [rule].
  ///
  /// Throws an [ArgumentError] for a rule that cannot count, or, on
  /// Valkey, a bucket longer than 200 bytes.
  Future<RateCount> hit({required CountedRule rule, required String bucket}) =>
      _count(op: _Op.hit, rule: rule, bucket: bucket);

  /// Reads whether a call of [bucket] under [rule] would pass, without
  /// counting it.
  Future<RateCount> peek({required CountedRule rule, required String bucket}) =>
      _count(op: _Op.peek, rule: rule, bucket: bucket);

  /// Gives back a call of [bucket] under [rule]; a blocked bucket stays
  /// blocked.
  Future<void> refund({required CountedRule rule, required String bucket}) async =>
      _count(op: _Op.refund, rule: rule, bucket: bucket);

  /// The counts of a [RateCounter.memory], by `<limit key>:<bucket>`;
  /// empty for another counter.
  Map<String, int> get counts {
    final answer = kitCall(op: _Op.counts, write: (arguments) => arguments.u64(_handle));
    final counts = <String, int>{
      for (var index = answer.u32(); index > 0; index--) answer.text(): answer.u64(),
    };
    answer.end();
    return counts;
  }

  /// Forgets every count and every block.
  void clear() => kitCall(op: _Op.clear, write: (arguments) => arguments.u64(_handle)).end();

  /// The decision of the operation [op] on [bucket] under [rule].
  Future<RateCount> _count({required int op, required CountedRule rule, required String bucket}) async {
    final answer = await ServiceMailbox.call(op, (arguments) {
      arguments.u64(_handle);
      writeCountedRule(rule)(arguments);
      arguments.text(bucket);
    });
    reportRateEvents(answer: answer, onEvent: onEvent);
    final count = switch (answer.u8()) {
      0 => RateCountAllowed(answer.i64()),
      1 => RateCountLimited(Duration(microseconds: answer.i64())),
      2 => RateCountUnavailable(Duration(microseconds: answer.i64())),
      3 => throw readCountedRefusal(answer),
      _ => const RateCountAllowed(0),
    };
    answer.end();
    return count;
  }

  /// Sets up a counter in [place].
  static int _initialize({required int place, required int client, required String prefix}) => kitCall(
    op: _Op.initialize,
    write: (arguments) => arguments
      ..u8(place)
      ..u64(client)
      ..text(prefix),
  ).u64();
}

/// Writes [rule], in the layout of the shape `rate_rule`.
void Function(KitWriter arguments) writeCountedRule(CountedRule rule) =>
    (arguments) => arguments
      ..text(rule.key)
      ..u32(rule.limit)
      ..i64(rule.window.inMicroseconds)
      ..i64(rule.penalty.inMicroseconds)
      ..i64(rule.maxPenalty.inMicroseconds)
      ..i64(rule.strikeMemory.inMicroseconds)
      ..u8(rule.isFailOpen ? 1 : 0);

/// The [ArgumentError] of a rule or a bucket the engine refused.
ArgumentError readCountedRefusal(KitReader answer) {
  final name = answer.text();
  final value = answer.text();
  return ArgumentError.value(int.tryParse(value) ?? value, name, answer.text());
}

/// Reads the events of a count, in the layout of the shape `rate_event`,
/// and gives each to [onEvent].
void reportRateEvents({required KitReader answer, required void Function(RateEvent event)? onEvent}) {
  for (var index = answer.u32(); index > 0; index--) {
    final event = answer.u8() == 0 ? RateOutage(answer.text()) : const RateRecovered();
    onEvent?.call(event);
  }
}
