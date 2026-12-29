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
  test('sends a call and reads its answer, or names its failure', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      final body = await utf8.decodeStream(request);
      request.response
        ..statusCode = request.uri.path == '/missing' ? 404 : 200
        ..headers.set('x-echo', '${request.method} $body')
        ..write(request.uri.path == '/big' ? 'x' * 100 : 'ok');
      await request.response.close();
    });
    final client = await CloudHttpClient.initialize(maxBytes: 64);
    addTearDown(client.dispose);
    final base = Uri.parse('http://127.0.0.1:${server.port}');

    final answer = await client.send(
      'POST',
      base.replace(path: '/a'),
      body: utf8.encode('hi'),
    );
    final missing = await client.send('GET', base.replace(path: '/missing'));

    expect(answer.status, 200);
    expect(answer.headers['x-echo'], 'POST hi');
    expect(utf8.decode(answer.body), 'ok');
    expect(missing.status, 404);
    await expectLater(
      client.send('GET', base.replace(path: '/big')),
      throwsA(isA<CloudHttpRefused>().having((f) => f.status, 'status', 200)),
    );
    await expectLater(
      client.send('GET', Uri.parse('http://127.0.0.1:1/')),
      throwsA(isA<CloudHttpUnavailable>()),
    );
    client.dispose();
    await expectLater(
      client.send('GET', base.replace(path: '/a')),
      throwsStateError,
    );
  });
}
