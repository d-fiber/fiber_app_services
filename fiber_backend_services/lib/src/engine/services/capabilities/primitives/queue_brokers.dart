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
import 'package:fiber_backend_services/src/engine/services/clients/cloud/signed_calls.dart';
import 'package:fiber_backend_services/src/engine/services/clients/http/cloud_http_client.dart';
import 'package:fiber_backend_services/src/engine/services/clients/valkey/valkey_exception.dart';
import 'package:fiber_backend_services/src/engine/services/clients/valkey/valkey_url.dart';

/// The operations of `engine_services` this file calls.
abstract final class _Op {
  /// `BROKER_SQS`.
  static const int sqs = 0x10D0;

  /// `BROKER_PUBSUB`.
  static const int pubsub = 0x10D1;

  /// `BROKER_DECLARE`.
  static const int declare = 0x10D2;

  /// `BROKER_PUBLISH`.
  static const int publish = 0x10D3;

  /// `BROKER_RECEIVE`.
  static const int receive = 0x10D4;

  /// `BROKER_EXTEND`.
  static const int extend = 0x10D5;

  /// `BROKER_ACKNOWLEDGE`.
  static const int acknowledge = 0x10D6;

  /// `BROKER_WAITING`.
  static const int waiting = 0x10D7;

  /// `BROKER_VALKEY`.
  static const int valkey = 0x10D8;

  /// `BROKER_VALKEY_DISPOSE`.
  static const int valkeyDispose = 0x10D9;

  /// `BROKER_VALKEY_DECLARE`.
  static const int valkeyDeclare = 0x10DA;

  /// `BROKER_VALKEY_PUBLISH`.
  static const int valkeyPublish = 0x10DB;

  /// `BROKER_VALKEY_RECEIVE`.
  static const int valkeyReceive = 0x10DC;

  /// `BROKER_VALKEY_EXTEND`.
  static const int valkeyExtend = 0x10DD;

  /// `BROKER_VALKEY_ACKNOWLEDGE`.
  static const int valkeyAcknowledge = 0x10DE;

  /// `BROKER_VALKEY_WAITING`.
  static const int valkeyWaiting = 0x10DF;
}

/// A message as a broker hands it out: the body its producer published,
/// how many times it was handed out before, and the receipt that extends
/// or acknowledges it.
///
/// ```dart
/// for (final message in await broker.receive(queue, now: now, max: 10, visibility: lease, wait: wait)) {
///   await run(message.body);
///   await broker.acknowledge(queue: queue, receipt: message.receipt, now: now);
/// }
/// ```
final class BrokerMessage {
  /// The body its producer published.
  final String body;

  /// How many times it was handed out before.
  final int redeliveries;

  /// The receipt that extends or acknowledges it.
  final String receipt;

  /// The message of [body], handed out [redeliveries] times before, which
  /// [receipt] extends or acknowledges.
  const BrokerMessage({required this.body, required this.redeliveries, required this.receipt});
}

/// The broker of a queue on a cloud, run in Rust by `fiber_scribe_core/services`:
/// SQS or Pub/Sub, written once for every language.
///
/// Every call carries the time the host gives. A failure throws as the
/// signed calls do, a queue that does not exist and may not be created as
/// a [StateError] that says how to create it.
///
/// ```dart
/// final broker = QueueBrokerHandle.sqs(api: sqs, endpoint: endpoint, region: 'eu-west-3', prefix: 'app-', create: true);
/// await broker.publish('mail', body, now: DateTime.now());
/// ```
final class QueueBrokerHandle {
  /// The number of the broker in Rust.
  final int _handle;

  /// The broker of SQS at [endpoint] of [region], its calls signed by
  /// [api], its queue names after [prefix], creating a missing queue when
  /// [isCreating].
  QueueBrokerHandle.sqs({
    required AwsSignedApi api,
    required Uri endpoint,
    required String region,
    required String prefix,
    required bool isCreating,
  }) : _handle = kitCall(
         op: _Op.sqs,
         write: (arguments) => arguments
           ..u64(api.handle)
           ..text('$endpoint')
           ..text(region)
           ..text(prefix)
           ..u8(isCreating ? 1 : 0),
       ).u64() {
    kitHandles.attach(this, _handle);
  }

  /// The broker of Pub/Sub in [project], at [emulator] when it is not
  /// Google, its calls through [api].
  QueueBrokerHandle.pubsub({
    required GoogleSignedApi api,
    required String project,
    required String prefix,
    required bool isCreating,
    String? emulator,
  }) : _handle = kitCall(
         op: _Op.pubsub,
         write: (arguments) => arguments
           ..u64(api.handle)
           ..text(project)
           ..optionalText(emulator)
           ..text(prefix)
           ..u8(isCreating ? 1 : 0),
       ).u64() {
    kitHandles.attach(this, _handle);
  }

  /// Declares [queue], creating it when the broker may; [dead] names its
  /// queue of dead letters, null for a queue of dead letters itself.
  ///
  /// Answers whether a subscription of Pub/Sub that existed already lacks
  /// the policy of its dead letters, which the host warns about.
  Future<bool> declare({required String queue, required DateTime now, String? dead}) => _call(
    op: _Op.declare,
    queue: queue,
    now: now,
    write: (arguments) => arguments.optionalText(dead),
    read: (answer) => answer.boolean(),
  );

  /// Publishes [body] on [queue].
  Future<void> publish({required String queue, required String body, required DateTime now}) => _call(
    op: _Op.publish,
    queue: queue,
    now: now,
    write: (arguments) => arguments.text(body),
    read: (_) {},
  );

  /// At most [max] messages of [queue], hidden for [visibility], waiting up
  /// to [wait] for one.
  Future<List<BrokerMessage>> receive({
    required String queue,
    required DateTime now,
    required int max,
    required Duration visibility,
    required Duration wait,
  }) => _call(
    op: _Op.receive,
    queue: queue,
    now: now,
    write: (arguments) => arguments
      ..u32(max)
      ..i64(visibility.inMilliseconds)
      ..i64(wait.inMilliseconds),
    read: (answer) => [
      for (var index = answer.u32(); index > 0; index--)
        BrokerMessage(
          body: answer.text(),
          redeliveries: answer.u32(),
          receipt: answer.text(),
        ),
    ],
  );

  /// Hides the message of [receipt] for [visibility] more.
  Future<void> extend({
    required String queue,
    required String receipt,
    required DateTime now,
    required Duration visibility,
  }) => _call(
    op: _Op.extend,
    queue: queue,
    now: now,
    write: (arguments) => arguments
      ..text(receipt)
      ..i64(visibility.inMilliseconds),
    read: (_) {},
  );

  /// Acknowledges the message of [receipt].
  Future<void> acknowledge({
    required String queue,
    required String receipt,
    required DateTime now,
  }) => _call(
    op: _Op.acknowledge,
    queue: queue,
    now: now,
    write: (arguments) => arguments.text(receipt),
    read: (_) {},
  );

  /// How many messages wait in [queue], or null for a broker that does not
  /// count them.
  Future<int?> waiting({required String queue, required DateTime now}) => _call(
    op: _Op.waiting,
    queue: queue,
    now: now,
    write: (_) {},
    read: (answer) => answer.boolean() ? answer.u64() : null,
  );

  /// The value [read] reads from the answer of [op] on [queue] at [now].
  Future<T> _call<T>({
    required int op,
    required String queue,
    required DateTime now,
    required void Function(KitWriter arguments) write,
    required T Function(KitReader answer) read,
  }) async {
    final answer = await ServiceMailbox.call(op, (arguments) {
      arguments
        ..u64(_handle)
        ..i64(now.millisecondsSinceEpoch)
        ..text(queue);
      write(arguments);
    });
    final code = answer.u8();
    if (code == 0) {
      final value = read(answer);
      answer.end();
      return value;
    }
    switch (code) {
      case 1:
        throw CloudHttpRefused(answer.u32(), answer.text());
      case 2:
        throw CloudHttpUnavailable(answer.text());
      case 4:
        throw CloudHttpTimedOut(answer.text());
      case 5:
        throw CloudConfigurationMissing(answer.text());
      case 6:
        throw CloudConfigurationInvalid(variable: answer.text(), expected: answer.text());
      default:
        throw StateError(answer.text());
    }
  }
}

/// What a receive on Valkey handed out, and what it did besides, for the
/// host to warn of.
final class ValkeyReceipt {
  /// The messages handed out.
  final List<BrokerMessage> messages;

  /// Whether the consumer group was gone and was made again.
  final bool isRegrouped;

  /// How many entries without a body were dropped.
  final int dropped;

  /// The [messages] a receive handed out, whether it made the consumer
  /// group again ([isRegrouped]), and how many entries without a body it
  /// [dropped].
  const ValkeyReceipt({
    required this.messages,
    required this.isRegrouped,
    required this.dropped,
  });
}

/// The broker of the queues on one Valkey, written once in
/// `engine-services`: one stream per queue, `<prefix>q:<queue>`, read by
/// the consumer group `workers`, a message being an entry whose field
/// `body` holds it and whose id is its receipt.
///
/// A receive claims first the messages another worker held past their
/// visibility, then reads new ones, waiting only when it claimed none,
/// on connections of its own per queue. A queue whose name ends in `-dead`
/// keeps about 10,000 entries. A call fails as a command to Valkey does:
/// a [ValkeyCommandFailure], a [ValkeyUnavailable], or a [StateError] once
/// disposed of.
///
/// ```dart
/// final broker = await ValkeyBrokerHandle.initialize(url, prefix: '', consumer: 'host-1');
/// await broker.declare('emails');
/// await broker.publish('emails', '{"id":"a"}');
/// ```
final class ValkeyBrokerHandle {
  /// The number of this broker in Rust.
  final int _handle;

  /// Whether [dispose] ran.
  bool _isDisposed = false;

  ValkeyBrokerHandle._({
    required ValkeyUrl url,
    required String prefix,
    required String consumer,
  }) : _handle = kitCall(
         op: _Op.valkey,
         write: (arguments) => arguments
           ..u64(url.handle)
           ..text(prefix)
           ..text(consumer),
       ).u64() {
    kitHandles.attach(this, _handle);
  }

  /// The broker of [url], its keys under [prefix], reading as [consumer],
  /// ready.
  static Future<ValkeyBrokerHandle> initialize({
    required ValkeyUrl url,
    required String prefix,
    required String consumer,
  }) async => ValkeyBrokerHandle._(url: url, prefix: prefix, consumer: consumer);

  /// Makes the consumer group of [queue], and its stream when missing.
  Future<void> declare(String queue) => _call(op: _Op.valkeyDeclare, queue: queue, write: (_) {}, read: (_) {});

  /// Adds [body] to the stream of [queue].
  Future<void> publish({required String queue, required String body}) => _call(
    op: _Op.valkeyPublish,
    queue: queue,
    write: (arguments) => arguments.text(body),
    read: (_) {},
  );

  /// At most [max] messages of [queue], hidden for [visibility], waiting up
  /// to [wait] for one.
  Future<ValkeyReceipt> receive({
    required String queue,
    required int max,
    required Duration visibility,
    required Duration wait,
  }) => _call(
    op: _Op.valkeyReceive,
    queue: queue,
    write: (arguments) => arguments
      ..u32(max)
      ..i64(visibility.inMilliseconds)
      ..i64(wait.inMilliseconds),
    read: (answer) => ValkeyReceipt(
      messages: [
        for (var index = answer.u32(); index > 0; index--)
          BrokerMessage(
            body: answer.text(),
            redeliveries: answer.u32(),
            receipt: answer.text(),
          ),
      ],
      isRegrouped: answer.boolean(),
      dropped: answer.u32(),
    ),
  );

  /// Hides the message of [receipt] for one more visibility.
  Future<void> extend({required String queue, required String receipt}) => _call(
    op: _Op.valkeyExtend,
    queue: queue,
    write: (arguments) => arguments.text(receipt),
    read: (_) {},
  );

  /// Acknowledges the message of [receipt] and deletes its entry.
  Future<void> acknowledge({required String queue, required String receipt}) => _call(
    op: _Op.valkeyAcknowledge,
    queue: queue,
    write: (arguments) => arguments.text(receipt),
    read: (_) {},
  );

  /// How many entries the stream of [queue] holds.
  Future<int?> waiting(String queue) => _call(
    op: _Op.valkeyWaiting,
    queue: queue,
    write: (_) {},
    read: (answer) => answer.boolean() ? answer.u64() : null,
  );

  /// Whether [dispose] ran, after which every call throws.
  bool get isDisposed => _isDisposed;

  /// Closes every connection of this broker; does nothing the second time.
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    kitCall(op: _Op.valkeyDispose, write: (arguments) => arguments.u64(_handle));
  }

  /// The value [read] reads from the answer of [op] on [queue].
  Future<T> _call<T>({
    required int op,
    required String queue,
    required void Function(KitWriter arguments) write,
    required T Function(KitReader answer) read,
  }) async {
    final answer = await ServiceMailbox.call(op, (arguments) {
      arguments
        ..u64(_handle)
        ..text(queue);
      write(arguments);
    });
    switch (answer.u8()) {
      case 0:
        final value = read(answer);
        answer.end();
        return value;
      case 1:
        throw ValkeyCommandFailure(answer.text());
      case 2:
        throw ValkeyUnavailable(answer.text());
      default:
        throw StateError(answer.text());
    }
  }
}
