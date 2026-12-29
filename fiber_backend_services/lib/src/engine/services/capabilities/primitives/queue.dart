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
import 'package:fiber_backend_services/src/engine/services/clients/valkey/valkey_exception.dart';

/// The operations of `engine_services` this file calls.
abstract final class _Op {
  /// `QUEUE_KEY`.
  static const int key = 0x1040;

  /// `DELAYED_PARK`.
  static const int park = 0x1041;

  /// `DELAYED_DEBOUNCE`.
  static const int debounce = 0x1042;

  /// `DELAYED_CANCEL`.
  static const int cancel = 0x1043;

  /// `DELAYED_CLAIM`.
  static const int claim = 0x1044;

  /// `DELAYED_REMOVE`.
  static const int remove = 0x1045;
}

/// The names of the keys the queues keep in Valkey, each starting with
/// [prefix], the prefix of the address of Valkey, written by the services
/// the same for every language.
///
/// ```dart
/// const keys = ValkeyQueueKeys('app:');
/// keys.delayed; // app:q:delayed
/// keys.unique('mail', 'welcome-42'); // app:q:unique:mail:welcome-42
/// ```
final class ValkeyQueueKeys {
  /// What every key starts with.
  final String prefix;

  /// The keys under [prefix].
  const ValkeyQueueKeys(this.prefix);

  /// The sorted set of the jobs that wait for their time.
  String get delayed => _key(kind: 0);

  /// The hash from the id of each parked job to its member.
  String get delayedIds => _key(kind: 1);

  /// The member a debounced job of [queue] holds under [key].
  String debounce({required String queue, required String key}) => _key(kind: 2, queue: queue, key: key);

  /// The key that keeps a second job of [queue] with the unique [key] out.
  String unique({required String queue, required String key}) => _key(kind: 3, queue: queue, key: key);

  /// The stream of [queue] on a Valkey broker.
  String stream(String queue) => _key(kind: 4, queue: queue);

  /// The key of [kind], of [queue] and [key] when it reads them.
  String _key({required int kind, String queue = '', String key = ''}) => kitCall(
    op: _Op.key,
    write: (arguments) => arguments
      ..text(prefix)
      ..u8(kind)
      ..text(queue)
      ..text(key),
  ).text();
}

/// The jobs that wait for their time in a Valkey, through [client], under
/// the keys of [keys]: one call of the services for each step, its script
/// sent by its digest.
///
/// A parked job is a member of the delayed set, the JSON object
/// `{"queue":...,"body":...}`, which the services write the same for every
/// binding, so any instance promotes the jobs another instance parked. The host keeps the loop that promotes the due jobs, and reads
/// each body itself.
///
/// Each method throws a [ValkeyCommandFailure] when Valkey refuses the
/// script, a [ValkeyUnavailable] when Valkey cannot be reached, and a
/// [StateError] once the client is closed.
///
/// ```dart
/// final delayed = ValkeyDelayedSet(client: client, keys: const ValkeyQueueKeys('app:'));
/// await delayed.park(queue: 'mail', body: body, id: 'job-1', delay: const Duration(minutes: 5));
/// ```
final class ValkeyDelayedSet {
  /// The client the scripts run on.
  final ValkeyClient client;

  /// The keys of the queues.
  final ValkeyQueueKeys keys;

  /// The delayed set under [keys], through [client].
  const ValkeyDelayedSet({required this.client, required this.keys});

  /// Parks the job [body] of [queue], of [id], for [delay].
  Future<void> park({
    required String queue,
    required String body,
    required String id,
    required Duration delay,
  }) => _call(
    op: _Op.park,
    write: (arguments) => arguments
      ..text(queue)
      ..text(body)
      ..text(id)
      ..u64(delay.inMilliseconds),
    read: (_) {},
  );

  /// Parks the job [body] of [queue], of [id], replacing the job
  /// [debounceKey] holds, for [quiet]; the key lives [lease] past it.
  Future<void> debounce({
    required String queue,
    required String debounceKey,
    required String body,
    required String id,
    required Duration quiet,
    required Duration lease,
  }) => _call(
    op: _Op.debounce,
    write: (arguments) => arguments
      ..text(queue)
      ..text(debounceKey)
      ..text(body)
      ..text(id)
      ..u64(quiet.inMilliseconds)
      ..u64(lease.inMilliseconds),
    read: (_) {},
  );

  /// Whether the parked job [id] was there and is cancelled.
  Future<bool> cancel(String id) => _call(
    op: _Op.cancel,
    write: (arguments) => arguments.text(id),
    read: (answer) => answer.boolean(),
  );

  /// The members of at most [turn] due jobs, each claimed for [lease].
  Future<List<String>> claim({required int turn, required Duration lease}) => _call(
    op: _Op.claim,
    write: (arguments) => arguments
      ..u64(turn)
      ..u64(lease.inMilliseconds),
    read: (answer) => answer.texts(),
  );

  /// Removes each of [done], a member and its id.
  Future<void> remove(List<DelayedDone> done) async {
    if (done.isEmpty) return;
    await _call(
      op: _Op.remove,
      write: (arguments) {
        arguments.u32(done.length);
        for (final job in done) {
          arguments
            ..text(job.member)
            ..text(job.id);
        }
      },
      read: (_) {},
    );
  }

  /// The value [read] reads from the answer of [op], the client and the
  /// prefix first, then what [write] writes.
  Future<T> _call<T>({
    required int op,
    required void Function(KitWriter arguments) write,
    required T Function(KitReader answer) read,
  }) async {
    final answer = await ServiceMailbox.call(op, (arguments) {
      arguments
        ..u64(client.handle)
        ..text(keys.prefix);
      write(arguments);
    });
    final code = answer.u8();
    if (code != 0) {
      final message = answer.text();
      if (code == 1) throw ValkeyCommandFailure(message);
      if (code == 2) throw ValkeyUnavailable(message);
      throw StateError(message);
    }
    final value = read(answer);
    answer.end();
    return value;
  }
}

/// A delayed job done, which [ValkeyDelayedSet.remove] takes out of the set:
/// the [member] [ValkeyDelayedSet.claim] gave and the [id] of its job.
///
/// ```dart
/// await delayed.remove([DelayedDone(member: member, id: job.id)]);
/// ```
final class DelayedDone {
  /// The member of the set, as [ValkeyDelayedSet.claim] gave it.
  final String member;

  /// The id of the job.
  final String id;

  /// The job of [id], held in the set as [member].
  const DelayedDone({required this.member, required this.id});
}
