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

import 'dart:convert';
import 'dart:io';

import 'package:fiber_backend_services/src/engine/services.dart';
import 'package:test/test.dart';

void main() {
  test('publishes, receives and acknowledges through SQS', () async {
    final targets = <String>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      final target = request.headers.value('x-amz-target')!;
      targets.add(target);
      await utf8.decodeStream(request);
      request.response.write(switch (target) {
        'AmazonSQS.GetQueueUrl' => '{"QueueUrl":"http://q/app-mail"}',
        'AmazonSQS.ReceiveMessage' =>
          '{"Messages":[{"Body":"b","ReceiptHandle":"r","Attributes":{"ApproximateReceiveCount":"2"}}]}',
        _ => '{}',
      });
      await request.response.close();
    });
    final http = await CloudHttpClient.initialize();
    addTearDown(http.dispose);
    final chain = AwsCredentialChainHandle({
      'AWS_ACCESS_KEY_ID': 'AKID',
      'AWS_SECRET_ACCESS_KEY': 'secret',
    }, http);
    final sqs = AwsSignedApi(chain, http, region: 'eu-west-3', service: 'sqs');
    final broker = QueueBrokerHandle.sqs(
      sqs,
      endpoint: Uri.parse('http://127.0.0.1:${server.port}/'),
      region: 'eu-west-3',
      prefix: 'app-',
      create: false,
    );
    final now = DateTime.utc(2026, 10, 22);

    await broker.publish('mail', 'hello', now: now);
    final received = await broker.receive(
      'mail',
      now: now,
      max: 10,
      visibility: const Duration(seconds: 30),
      wait: Duration.zero,
    );
    await broker.acknowledge('mail', received.single.receipt, now: now);

    expect(received.single.body, 'b');
    expect(received.single.redeliveries, 1);
    expect(received.single.receipt, 'r');
    expect(targets, [
      'AmazonSQS.GetQueueUrl',
      'AmazonSQS.SendMessage',
      'AmazonSQS.ReceiveMessage',
      'AmazonSQS.DeleteMessage',
    ]);
  });
}
