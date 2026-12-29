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

import 'package:fiber_backend_services/src/engine/engine.dart';
import 'package:test/test.dart';

import '../support/http.dart';

const _token = 'a-metrics-token-of-thirty-two-chars';

const _routes = [
  EngineRoute(
    methods: ['GET'],
    pattern: '/_health/live',
    isCors: false,
    isSecurityHeaders: false,
    answer: EngineAnswer.health,
  ),
  EngineRoute(
    methods: ['GET'],
    pattern: '/_health/ready',
    isCors: false,
    isSecurityHeaders: false,
    answer: EngineAnswer.health,
  ),
  EngineRoute(
    methods: [],
    pattern: '/_health/<rest|.*>',
    isCors: false,
    isSecurityHeaders: false,
    answer: EngineAnswer.health,
  ),
  EngineRoute(methods: [], pattern: '/_metrics', isCors: false, isSecurityHeaders: false, answer: EngineAnswer.metrics),
  EngineRoute(methods: ['GET'], pattern: '/'),
];

void main() {
  late EngineServer server;
  late List<String> served;

  setUp(() {
    served = [];
    server = EngineServer.start(
      settings: local,
      routes: _routes,
      metricsToken: _token,
      onRequest: (request) {
        served.add(request.head.path);
        request.respond(200);
      },
    );
  });

  tearDown(() => server.shutdown(grace: const Duration(seconds: 1)));

  test('the engine answers the probes itself, without Dart', () async {
    final live = await send(server: server, method: 'GET', path: '/_health/live');
    final refused = await send(server: server, method: 'POST', path: '/_health/live');
    final missing = await send(server: server, method: 'GET', path: '/_health/deep');
    final ready = await send(server: server, method: 'GET', path: '/_health/ready');

    expect(live.status, 200);
    expect(live.body, '{"status":"live"}');
    expect(live.headers['cache-control'], 'no-store');
    expect(refused.status, 405);
    expect(missing.status, 404);
    expect(ready.status, 503);
    expect(ready.body, '{"status":"unavailable"}');
    expect(served, isEmpty);
  });

  test('the engine answers the metrics to the bearer of the token only', () async {
    await send(server: server, method: 'GET', path: '/');

    final page = await send(
      server: server,
      method: 'GET',
      path: '/_metrics',
      headers: {'authorization': 'Bearer $_token'},
    );
    final stranger = await send(
      server: server,
      method: 'GET',
      path: '/_metrics',
      headers: {'authorization': 'Bearer nope'},
    );

    expect(page.status, 200);
    expect(page.headers['content-type'], 'text/plain; version=0.0.4');
    expect(page.body, contains('http_requests_total'));
    expect(stranger.status, 404);
    expect(served, ['/']);
  });

  test(
    'a token under 32 characters stops the start without being quoted',
    () => expect(
      () => EngineServer.start(settings: local, metricsToken: 'short-token-4b1e', onRequest: (_) {}),
      throwsA(
        isA<EngineStartError>()
            .having((error) => error.message, 'message', contains('METRICS_TOKEN'))
            .having((error) => error.message, 'message', isNot(contains('short-token-4b1e'))),
      ),
    ),
  );
}
