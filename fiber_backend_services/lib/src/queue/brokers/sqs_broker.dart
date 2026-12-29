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

import 'package:fiber_backend_services/src/clients/cloud/aws/aws_api.dart';
import 'package:fiber_backend_services/src/clients/cloud/aws/aws_credential_chain.dart';
import 'package:fiber_backend_services/src/clients/cloud/http/cloud_client.dart';
import 'package:fiber_backend_services/src/engine/services.dart' show QueueBrokerHandle;
import 'package:fiber_backend_services/src/queue/addressing/queue_url.dart';
import 'package:fiber_backend_services/src/queue/brokers/broker.dart';
import 'package:fiber_backend_services/src/types/values/clock.dart';

/// A broker on Amazon SQS, for AWS.
///
/// On AWS, SQS is the queue service that needs nothing to run or back
/// up, and the role of the container signs its calls without a secret in
/// the environment.
///
/// It speaks the JSON protocol of SQS through `cloud`. Each queue is
/// a standard queue named `<prefix><name>`, and [ReceivedMessage.redeliveries]
/// comes from `ApproximateReceiveCount`. A read waits up to twenty seconds
/// (`WaitTimeSeconds`), and hides the messages for the visibility asked
/// (`VisibilityTimeout`, in whole seconds rounded up), which [extend]
/// pushes with `ChangeMessageVisibility`. A queue that does not exist stops the start
/// unless the address says `create=true`.
///
/// `QueueCapability.initialize` builds it from an `sqs://` address.
///
/// ```dart
/// final broker = await SqsBroker.initialize(QueueUrl.parse('sqs://eu-west-3') as SqsQueueUrl);
/// await QueueCapability.initializeWith(broker, queues: [welcomeEmails]);
/// ```
final class SqsBroker implements Broker {
  /// The signed calls to SQS, which [dispose] releases.
  final AwsApi _api;

  /// The broker in Rust, which speaks the JSON protocol of SQS and keeps
  /// the address of each queue once looked up.
  final QueueBrokerHandle _broker;

  /// The broker of [url] over [_api].
  SqsBroker._({required SqsQueueUrl url, required this._api})
    : _broker = QueueBrokerHandle.sqs(
        api: _api.engine,
        endpoint: url.endpoint,
        region: url.region,
        prefix: url.prefix,
        isCreating: url.isCreating,
      );

  /// A broker of the queues [url] names, signing with [credentials] and
  /// calling through [client], new ones by default.
  static Future<SqsBroker> initialize({
    required SqsQueueUrl url,
    AwsCredentialChain? credentials,
    CloudClient? client,
  }) async => SqsBroker._(
    url: url,
    api: await AwsApi.initialize(region: url.region, service: 'sqs', credentials: credentials, client: client),
  );

  /// Looks the address of [queue] up again, creating the queue when the
  /// address of the broker says `create=true`.
  ///
  /// Throws a [StateError] for a queue that does not exist and may not be
  /// created, saying how to create it.
  @override
  Future<void> declare(String queue) => cloudCall(() => _broker.declare(queue: queue, now: Clock.now()));

  @override
  Future<void> publish({required String queue, required String body}) =>
      cloudCall(() => _broker.publish(queue: queue, body: body, now: Clock.now()));

  /// At most [max] messages of [queue], 1 to 10, waiting up to [wait], at
  /// most 20 seconds, on connections of their own.
  @override
  Future<List<ReceivedMessage>> receive({
    required String queue,
    required int max,
    required Duration visibility,
    required Duration wait,
  }) async =>
      (await cloudCall(
            () => _broker.receive(
              queue: queue,
              now: Clock.now(),
              max: max,
              visibility: visibility,
              wait: wait,
            ),
          ))
          .map(
            (message) => ReceivedMessage(
              body: message.body,
              redeliveries: message.redeliveries,
              receipt: message.receipt,
            ),
          )
          .toList();

  @override
  Future<void> extend({
    required String queue,
    required ReceivedMessage message,
    required Duration visibility,
  }) => cloudCall(
    () => _broker.extend(
      queue: queue,
      receipt: message.receipt as String,
      now: Clock.now(),
      visibility: visibility,
    ),
  );

  @override
  Future<void> acknowledge({required String queue, required ReceivedMessage message}) => cloudCall(
    () => _broker.acknowledge(queue: queue, receipt: message.receipt as String, now: Clock.now()),
  );

  @override
  Future<int?> waiting(String queue) => cloudCall(() => _broker.waiting(queue: queue, now: Clock.now()));

  @override
  Future<void> dispose() async => _api.dispose();
}
