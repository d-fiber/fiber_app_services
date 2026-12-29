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

final class _Provider {
  final Uri base;
  final List<String> seen = [];

  _Provider(this.base);
}

Future<_Provider> _provider(int status) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  final provider = _Provider(Uri.parse('http://127.0.0.1:${server.port}'));
  server.listen((request) async {
    provider.seen.add(
      '${request.uri.path} ${await utf8.decodeStream(request)}',
    );
    request.response
      ..statusCode = status
      ..write('nope');
    await request.response.close();
  });
  return provider;
}

void main() {
  late CloudHttpClient client;

  setUp(() async {
    client = await CloudHttpClient.initialize();
    addTearDown(client.dispose);
  });

  Future<SmsDriverHandle> brevo(Uri base) =>
      SmsDriverHandle.initializeBrevo(client: client, base: base, key: 'k', sender: 'Fiber');

  test('sends a message through the driver of its provider', () async {
    final provider = await _provider(200);
    final driver = await brevo(provider.base);

    await driver.send(to: '+33612345678', text: 'hi', now: DateTime.now());

    const body =
        '{"sender":"Fiber","recipient":"33612345678",'
        '"content":"hi","type":"transactional"}';
    expect(provider.seen, ['/v3/transactionalSMS/send $body']);
  });

  test('names a refusal and a busy provider apart', () async {
    final refusing = await _provider(400);
    final busy = await _provider(503);

    final refused = (await brevo(
      refusing.base,
    )).send(to: '+33612345678', text: 'hi', now: DateTime.now());

    await expectLater(
      refused,
      throwsA(
        isA<CloudHttpRefused>()
            .having((failure) => failure.status, 'status', 400)
            .having(
              (failure) => failure.message,
              'message',
              'Brevo answered 400: nope',
            ),
      ),
    );
    await expectLater(
      (await brevo(
        busy.base,
      )).send(to: '+33612345678', text: 'hi', now: DateTime.now()),
      throwsA(isA<CloudHttpUnavailable>()),
    );
  });

  test('refuses a driver of Twilio without exactly one origin', () async {
    Future<SmsDriverHandle> twilio({String? from, String? messagingService}) => SmsDriverHandle.initializeTwilio(
      client: client,
      base: Uri.https('api.twilio.com'),
      account: 'AC1',
      user: 'u',
      secret: 's',
      from: from,
      messagingService: messagingService,
    );

    final driver = await twilio(from: '+15550001');

    await expectLater(twilio(), throwsArgumentError);
    await expectLater(
      twilio(from: '+15550001', messagingService: 'MG9'),
      throwsArgumentError,
    );
    expect(driver, isA<SmsDriverHandle>());
  });
}
