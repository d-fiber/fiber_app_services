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
  /// `WEBHOOK_DELIVERY_KEY`.
  static const int key = 0x1057;

  /// `WEBHOOK_DELIVERY_CLAIM`.
  static const int claim = 0x1058;

  /// `WEBHOOK_DELIVERY_SETTLE`.
  static const int settle = 0x1059;
}

/// What a claim of a webhook delivery found.
enum WebhookDeliveryClaim {
  /// The delivery was free and is now taken: the route runs.
  taken,

  /// Another instance runs the route: a `409`, which the sender retries.
  handling,

  /// The delivery was handled: a `200` without the route.
  handled,
}

/// The deliveries of the webhook senders, kept in Valkey by the engine so
/// that every instance sees them.
///
/// A sender delivers an event again when it saw no answer in time, and
/// two instances may receive the two deliveries at once: a mark taken with
/// `SET NX` lets only one of them run the route. The mark is `handling`
/// while the route runs, `handled` once it answered below 500, and is
/// removed when it answered 500 or more, so the retry runs. Durations reach
/// Valkey in whole seconds.
///
/// Each method that reaches Valkey throws a [ValkeyCommandFailure] when
/// Valkey refuses a command, a [ValkeyUnavailable] when it cannot be
/// reached, and a [StateError] once the client is closed.
///
/// ```dart
/// final deliveries = WebhookDeliveries(client);
/// final key = WebhookDeliveries.keyOf(prefix: '', secret: 'RESEND_WEBHOOK_SECRET', signed: 'msg_1');
/// await deliveries.claim(key, handlingFor: const Duration(minutes: 5)); // WebhookDeliveryClaim.taken
/// await deliveries.settle(key, status: 200, rememberFor: const Duration(days: 7));
/// ```
final class WebhookDeliveries {
  /// The client the commands run on.
  final ValkeyClient client;

  /// The deliveries kept through [client].
  const WebhookDeliveries(this.client);

  /// The key of the delivery that [signed] identifies, among those of the
  /// sender whose secret the variable [secret] holds, under the [prefix]
  /// of the open Valkey: `<prefix>scribe:webhook:<secret>:<digest>`.
  static String keyOf({required String prefix, required String secret, required String signed}) => kitCall(
    op: _Op.key,
    write: (arguments) => arguments
      ..text(prefix)
      ..text(secret)
      ..text(signed),
  ).text();

  /// Takes the delivery under [key] for [handlingFor], unless an instance
  /// already took or handled it.
  Future<WebhookDeliveryClaim> claim({required String key, required Duration handlingFor}) => _call(
    op: _Op.claim,
    key: key,
    write: (arguments) => arguments.i64(handlingFor.inMilliseconds),
    read: (answer) => switch (answer.u8()) {
      0 => WebhookDeliveryClaim.taken,
      2 => WebhookDeliveryClaim.handled,
      _ => WebhookDeliveryClaim.handling,
    },
  );

  /// Marks the delivery under [key] handled for [rememberFor] after an
  /// answer of [status] below 500, and gives it back otherwise.
  Future<void> settle({required String key, required int status, required Duration rememberFor}) => _call(
    op: _Op.settle,
    key: key,
    write: (arguments) => arguments
      ..u32(status)
      ..i64(rememberFor.inMilliseconds),
    read: (_) {},
  );

  /// The value [read] reads from the answer of [op] on [key], the client
  /// and the key first, then what [write] writes.
  Future<T> _call<T>({
    required int op,
    required String key,
    required void Function(KitWriter arguments) write,
    required T Function(KitReader answer) read,
  }) async {
    final answer = await ServiceMailbox.call(op, (arguments) {
      arguments
        ..u64(client.handle)
        ..text(key);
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
