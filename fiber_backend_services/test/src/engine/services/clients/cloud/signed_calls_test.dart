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
  late HttpServer server;
  late CloudHttpClient http;
  final seen = <HttpHeaders>[];

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0)
      ..listen((request) async {
        seen.add(request.headers);
        request.response.write(
          request.uri.path.endsWith('/token') ? jsonEncode({'access_token': 'ya29', 'expires_in': 3599}) : 'ok',
        );
        await request.response.close();
      });
    http = await CloudHttpClient.initialize();
  });

  tearDown(() async {
    http.dispose();
    await server.close(force: true);
    seen.clear();
  });

  test('signs a call to S3 with the credentials of the environment', () async {
    final chain = AwsCredentialChainHandle(
      variables: {
        'AWS_ACCESS_KEY_ID': 'AKID',
        'AWS_SECRET_ACCESS_KEY': 'secret',
      },
      client: http,
    );
    final s3 = AwsSignedApi(
      chain: chain,
      client: http,
      region: 'eu-west-3',
      service: 's3',
      isS3: true,
    );

    final answer = await s3.send(
      method: 'PUT',
      uri: Uri.parse('http://127.0.0.1:${server.port}/bucket/key'),
      now: DateTime.utc(2015, 8, 30, 12, 36),
      body: utf8.encode('hello'),
    );

    expect(answer.status, 200);
    expect(seen.single.value('x-amz-date'), '20150830T123600Z');
    expect(
      seen.single.value('authorization'),
      startsWith(
        'AWS4-HMAC-SHA256 Credential=AKID/20150830/eu-west-3/s3/aws4_request',
      ),
    );
    expect((await chain.current(DateTime.utc(2026))).accessKeyId, 'AKID');
  });

  test('names a configuration that holds no credentials', () async {
    final chain = AwsCredentialChainHandle(variables: const {}, client: http);

    await expectLater(
      chain.current(DateTime.utc(2026)),
      throwsA(isA<CloudConfigurationMissing>()),
    );
  });

  test('sends a call to Google with the token of the account', () async {
    final account = GoogleMetadataAccount(
      client: http,
      host: '127.0.0.1:${server.port}',
    );
    final api = GoogleSignedApi(client: http, account: account);

    await api.send(
      method: 'GET',
      uri: Uri.parse('http://127.0.0.1:${server.port}/storage'),
      now: DateTime.utc(2026),
      contentType: 'application/json',
    );

    expect(seen.first.value('metadata-flavor'), 'Google');
    expect(seen.last.value('authorization'), 'Bearer ya29');
    expect(seen.last.value('content-type'), 'application/json');
  });
}
