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

import 'package:crypto/crypto.dart';
import 'package:fiber_backend_services/fiber_backend_services.dart';
import 'package:fiber_backend_services/src/clients/cloud/aws/aws_api.dart';
import 'package:fiber_backend_services/src/clients/cloud/aws/aws_credential_chain.dart';
import 'package:fiber_backend_services/src/sms/drivers/brevo_sender.dart';
import 'package:fiber_backend_services/src/sms/drivers/ovh_sender.dart';
import 'package:fiber_backend_services/src/sms/drivers/sns_sender.dart';
import 'package:fiber_backend_services/src/sms/drivers/twilio_sender.dart';
import 'package:fiber_backend_services/src/sms/drivers/vonage_sender.dart';
import 'package:test/test.dart';

import '../support/fake_provider.dart';

void main() {
  late FakeProvider provider;
  final message = SmsMessage(to: '+33612345678', text: 'Your code is 123456');

  setUp(() async => provider = await FakeProvider.start());
  tearDown(() => provider.dispose());

  String basic({required String user, required String secret}) =>
      'Basic ${base64.encode(utf8.encode('$user:$secret'))}';

  group('Twilio', () {
    Future<TwilioSender> sender() => TwilioSender.initialize(
      account: 'AC1',
      user: 'SK1',
      secret: 'key-secret',
      from: '+15005550006',
      base: provider.uri,
    );

    test('refuses at initialize both a number and a messaging service, or neither', () async {
      // Arrange
      Future<TwilioSender> initialize({String? from, String? messagingService}) => TwilioSender.initialize(
        account: 'AC1',
        user: 'SK1',
        secret: 'key-secret',
        from: from,
        messagingService: messagingService,
        base: provider.uri,
      );

      // Act
      final both = initialize(from: '+15005550006', messagingService: 'MG1');
      final neither = initialize();

      // Assert
      await expectLater(both, throwsA(isA<SmsSenderRefused>()));
      await expectLater(neither, throwsA(isA<SmsSenderRefused>()));
      expect(provider.received, isEmpty);
    });

    test('posts the message as a form, signed in with the key', () async {
      provider.answers['/2010-04-01/Accounts/AC1/Messages.json'] = const ProviderAnswer(status: 201, body: '{}');
      await (await sender()).send(message);
      final request = provider.received.single;
      expect(request.headers['authorization'], basic(user: 'SK1', secret: 'key-secret'));
      expect(request.form, {
        'To': '+33612345678',
        'Body': 'Your code is 123456',
        'From': '+15005550006',
      });
    });

    test('tries a 429 again, and refuses a 400 for good', () async {
      const path = '/2010-04-01/Accounts/AC1/Messages.json';
      provider.answers[path] = const ProviderAnswer(status: 429, body: '{"code":20429}');
      await expectLater(
        (await sender()).send(message),
        throwsA(isA<CloudUnavailable>()),
      );
      provider.answers[path] = const ProviderAnswer(status: 400, body: '{"code":21211}');
      await expectLater((await sender()).send(message), throwsA(isA<CloudRefusal>()));
    });
  });

  group('SNS', () {
    test(
      'publishes to the number as a transactional message, signed',
      () async {
        final sender = await SnsSender.initialize(
          api: await AwsApi.initialize(
            region: 'eu-west-3',
            service: 'sns',
            credentials: await AwsCredentialChain.initialize(
              environment: {
                'AWS_ACCESS_KEY_ID': 'AKIDEXAMPLE',
                'AWS_SECRET_ACCESS_KEY': 'secret',
              },
            ),
          ),
          region: 'eu-west-3',
          senderId: 'Scribe',
          base: provider.uri.replace(path: '/'),
        );
        await sender.send(message);
        final request = provider.received.single;
        expect(
          request.headers['authorization'],
          startsWith('AWS4-HMAC-SHA256 Credential=AKIDEXAMPLE/'),
        );
        expect(request.form, {
          'Action': 'Publish',
          'Version': '2010-03-31',
          'PhoneNumber': '+33612345678',
          'Message': 'Your code is 123456',
          'MessageAttributes.entry.1.Name': 'AWS.SNS.SMS.SMSType',
          'MessageAttributes.entry.1.Value.DataType': 'String',
          'MessageAttributes.entry.1.Value.StringValue': 'Transactional',
          'MessageAttributes.entry.2.Name': 'AWS.SNS.SMS.SenderID',
          'MessageAttributes.entry.2.Value.DataType': 'String',
          'MessageAttributes.entry.2.Value.StringValue': 'Scribe',
        });
      },
    );

    test('tries a throttled 400 again', () async {
      provider.answers['/'] = const ProviderAnswer(
        status: 400,
        body: '<ErrorResponse><Error><Code>Throttling</Code></Error></ErrorResponse>',
      );
      final sender = await SnsSender.initialize(
        api: await AwsApi.initialize(
          region: 'eu-west-3',
          service: 'sns',
          credentials: await AwsCredentialChain.initialize(
            environment: {
              'AWS_ACCESS_KEY_ID': 'AKIDEXAMPLE',
              'AWS_SECRET_ACCESS_KEY': 'secret',
            },
          ),
        ),
        region: 'eu-west-3',
        base: provider.uri.replace(path: '/'),
      );
      await expectLater(sender.send(message), throwsA(isA<CloudUnavailable>()));
    });
  });

  group('Vonage', () {
    Future<VonageSender> sender() => VonageSender.initialize(
      key: 'key',
      secret: 'secret',
      from: 'Scribe',
      base: provider.uri,
    );

    test(
      'posts the number without its plus, and unicode when needed',
      () async {
        provider.answers['/sms/json'] = const ProviderAnswer(status: 200, body: '{"messages":[{"status":"0"}]}');
        await (await sender()).send(SmsMessage(to: '+33612345678', text: 'Code : é'));
        final request = provider.received.single;
        expect(request.headers['authorization'], basic(user: 'key', secret: 'secret'));
        expect(request.form, {
          'from': 'Scribe',
          'to': '33612345678',
          'text': 'Code : é',
          'type': 'unicode',
        });
      },
    );

    test('reads the status of the message in a 200', () async {
      provider.answers['/sms/json'] = const ProviderAnswer(status: 200, body: '{"messages":[{"status":"1"}]}');
      await expectLater(
        (await sender()).send(message),
        throwsA(isA<CloudUnavailable>()),
      );
      provider.answers['/sms/json'] = const ProviderAnswer(status: 200, body: '{"messages":[{"status":"7"}]}');
      await expectLater((await sender()).send(message), throwsA(isA<CloudRefusal>()));
    });
  });

  group(
    'Brevo',
    () => test('posts a transactional message with the key in a header', () async {
      provider.answers['/v3/transactionalSMS/send'] = const ProviderAnswer(status: 201, body: '{}');
      await (await BrevoSender.initialize(
        key: 'xkeysib-1',
        sender: 'Scribe',
        base: provider.uri,
      )).send(message);
      final request = provider.received.single;
      expect(request.headers['api-key'], 'xkeysib-1');
      expect(request.json, {
        'sender': 'Scribe',
        'recipient': '33612345678',
        'content': 'Your code is 123456',
        'type': 'transactional',
      });
    }),
  );

  group('OVHcloud', () {
    test('signs the job with the secret, on the time of the server', () async {
      provider.answers['/1.0/auth/time'] = const ProviderAnswer(status: 200, body: '1791677479');
      provider.answers['/1.0/sms/sms-ab1-1/jobs'] = const ProviderAnswer(
        status: 200,
        body: '{"ids":[1],"invalidReceivers":[]}',
      );
      await (await OvhSender.initialize(
        applicationKey: 'ak',
        applicationSecret: 'as',
        consumerKey: 'ck',
        service: 'sms-ab1-1',
        sender: 'Scribe',
        base: provider.uri,
      )).send(message);
      final job = provider.received.last;
      final timestamp = job.headers['x-ovh-timestamp']!;
      final expected = sha1.convert(
        utf8.encode(
          'as+ck+POST+${provider.uri.replace(path: '/1.0/sms/sms-ab1-1/jobs')}'
          '+${job.body}+$timestamp',
        ),
      );
      expect(job.headers['x-ovh-signature'], '\$1\$$expected');
      expect(job.headers['x-ovh-application'], 'ak');
      expect(job.headers['x-ovh-consumer'], 'ck');
      expect(job.json, containsPair('receivers', ['+33612345678']));
      expect(job.json, containsPair('noStopClause', true));
    });

    test(
      'refuses a number OVHcloud lists as invalid, though it answers 200',
      () async {
        provider.answers['/1.0/auth/time'] = const ProviderAnswer(status: 200, body: '1791677479');
        provider.answers['/1.0/sms/sms-ab1-1/jobs'] = const ProviderAnswer(
          status: 200,
          body: '{"ids":[],"invalidReceivers":["+33612345678"]}',
        );
        final sender = await OvhSender.initialize(
          applicationKey: 'ak',
          applicationSecret: 'as',
          consumerKey: 'ck',
          service: 'sms-ab1-1',
          sender: 'Scribe',
          base: provider.uri,
        );
        await expectLater(sender.send(message), throwsA(isA<CloudRefusal>()));
      },
    );
  });
}
