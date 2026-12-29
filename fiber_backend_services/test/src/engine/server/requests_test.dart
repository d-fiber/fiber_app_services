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

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fiber_backend_services/src/engine/engine.dart';
import 'package:test/test.dart';

import '../support/http.dart';

void main() {
  late EngineServer server;
  final logs = <LogRecord>[];

  tearDown(() => server.shutdown(grace: const Duration(seconds: 1)));

  test(
    'a routed request reaches Dart with its parameters and is answered',
    () async {
      server = EngineServer.start(
        settings: local,
        routes: const [
          EngineRoute(methods: ['GET'], pattern: '/todos/<id>'),
        ],
        onRequest: (request) => request.respond(
          200,
          headers: const [HeaderField(name: 'content-type', value: 'application/json')],
          body: utf8.encode(
            jsonEncode({
              'id': request.head.params['id'],
              'query': request.head.query,
              'pattern': request.head.pattern,
            }),
          ),
        ),
      );
      final reply = await send(
        server: server,
        method: 'GET',
        path: '/todos/42?done=1',
      );
      final status = reply.status;
      final headers = reply.headers;
      final body = reply.body;
      expect(status, 200);
      expect(jsonDecode(body), {
        'id': '42',
        'query': 'done=1',
        'pattern': '/todos/<id>',
      });
      expect(headers['x-request-id'], hasLength(36));
      expect(
        headers['content-security-policy'],
        contains("default-src 'none'"),
      );
    },
  );

  test('a route that throws is answered 500 at once', () async {
    final errors = <Object>[];
    server = EngineServer.start(
      settings: local,
      routes: const [
        EngineRoute(methods: ['GET'], pattern: '/sync'),
        EngineRoute(methods: ['GET'], pattern: '/async'),
      ],
      onRequest: (request) {
        if (request.head.path == '/sync') throw StateError('sync failure');
        return Future<void>.delayed(
          Duration.zero,
          () => throw StateError('async failure'),
        );
      },
      onError: (error, _) => errors.add(error),
    );
    expect((await send(server: server, method: 'GET', path: '/sync')).status, 500);
    expect((await send(server: server, method: 'GET', path: '/async')).status, 500);
    expect(errors.map((error) => '$error'), [
      'Bad state: sync failure',
      'Bad state: async failure',
    ]);
  });

  test('the engine answers a path no route answers without Dart', () async {
    server = EngineServer.start(
      settings: local,
      routes: const [
        EngineRoute(methods: ['GET'], pattern: '/'),
      ],
      onRequest: (_) => fail('the request must not reach Dart'),
    );
    final reply = await send(server: server, method: 'GET', path: '/nothing');
    final status = reply.status;
    final body = reply.body;
    expect(status, 404);
    expect(body, contains('"kind":"missing"'));
  });

  test(
    'a header name that cannot be sent is answered 500 and logged',
    () async {
      logs.clear();
      server = EngineServer.start(
        settings: local,
        routes: const [
          EngineRoute(methods: ['GET'], pattern: '/'),
        ],
        onRequest: (request) => request.respond(
          200,
          headers: const [HeaderField(name: 'x v\r\nSet-Cookie', value: 'x=1')],
        ),
        onLog: logs.add,
      );
      final reply = await send(server: server, method: 'GET', path: '/');
      final status = reply.status;
      final headers = reply.headers;
      expect(status, 500);
      expect(headers['set-cookie'], isNull);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(
        logs.map((record) => record.message),
        contains('a response header cannot be sent, answered 500 instead'),
      );
    },
  );

  test(
    'a route past its deadline is answered 503 and a late answer is late',
    () async {
      final late = Completer<EngineStatus>();
      server = EngineServer.start(
        settings: local,
        routes: const [
          EngineRoute(
            methods: ['GET'],
            pattern: '/slow',
            deadline: Duration(milliseconds: 200),
          ),
        ],
        onRequest: (request) async {
          await Future<void>.delayed(const Duration(milliseconds: 400));
          late.complete(request.respond(200));
        },
      );
      final reply = await send(server: server, method: 'GET', path: '/slow');
      final status = reply.status;
      expect(status, 503);
      expect(await late.future, EngineStatus.late);
    },
  );

  test('the access record of each request reaches Dart', () async {
    logs.clear();
    server = EngineServer.start(
      settings: const EngineSettings(address: '127.0.0.1', port: 0),
      routes: const [
        EngineRoute(methods: ['GET'], pattern: '/'),
      ],
      onRequest: (request) => request.respond(204),
      onLog: logs.add,
    );
    await send(server: server, method: 'GET', path: '/?token=secret');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final access = logs.where((record) => record.logger == 'http:access');
    expect(access, hasLength(1));
    expect(access.single.fields['query'], 'token=secret');
    expect(access.single.fields['status'], 204);
  });

  test('the metrics count a route under its pattern', () async {
    server = EngineServer.start(
      settings: const EngineSettings(
        address: '127.0.0.1',
        port: 0,
        isAccessLogged: false,
        metricsPrefix: 'scribe',
      ),
      routes: const [
        EngineRoute(methods: ['GET'], pattern: '/todos/<id>'),
      ],
      onRequest: (request) => request.respond(200),
    );
    await send(server: server, method: 'GET', path: '/todos/1');
    expect(
      server.metrics(),
      contains(
        'scribe_http_requests_total{method="GET",route="/todos/<id>",status="2xx"} 1',
      ),
    );
  });

  test('a worker reads the metrics of the server it is attached to', () async {
    server = EngineServer.start(
      settings: const EngineSettings(
        address: '127.0.0.1',
        port: 0,
        isAccessLogged: false,
        metricsPrefix: 'scribe',
      ),
      routes: const [
        EngineRoute(methods: ['GET'], pattern: '/todos/<id>'),
      ],
      onRequest: (request) => request.respond(200),
    );
    final worker = EngineWorker.attach(
      address: server.address,
      onRequest: (request) => request.respond(200),
    );
    await send(server: server, method: 'GET', path: '/todos/1');

    final metrics = worker.metrics();
    worker.close();

    expect(metrics, contains('scribe_http_requests_total{method="GET"'));
    expect(worker.metrics, throwsStateError);
  });

  test(
    'a header value the engine does not send answers 500, the name in its log',
    () async {
      final logged = <LogRecord>[];
      server = EngineServer.start(
        settings: local,
        routes: const [
          EngineRoute(methods: ['GET'], pattern: '/<case>'),
        ],
        onRequest: (request) {
          final echoed = request.head.header('x-name')!;
          final value = switch (request.head.params['case']) {
            'echo' => echoed,
            'split' => 'a\r\nSet-Cookie: x=1',
            'bell' => 'bell\u0007',
            _ => 'a tab\there',
          };
          request.respond(
            204,
            headers: [HeaderField(name: 'x-v', value: value)],
          );
        },
        onLog: logged.add,
      );

      final answers = <String>[];
      for (final path in ['/echo', '/split', '/bell', '/tab']) {
        final client = await Socket.connect('127.0.0.1', server.port);
        client.add(
          latin1.encode(
            'GET $path HTTP/1.1\r\nHost: localhost\r\nx-name: café\r\n'
            'Connection: close\r\n\r\n',
          ),
        );
        answers.add(latin1.decode(await client.expand((chunk) => chunk).toList()));
      }

      expect(answers.take(3), everyElement(startsWith('HTTP/1.1 500')));
      expect(answers.last, startsWith('HTTP/1.1 204'));
      expect(answers.last.toLowerCase(), contains('x-v: a tab\there'));
      expect(logged.map((record) => record.fields['header']).toList(), ['x-v', 'x-v', 'x-v']);
      expect(logged.join(), isNot(contains('caf')));
    },
  );

  test(
    'a HEAD on a GET route gets the headers of the answer and no body',
    () async {
      final methods = <String>[];
      server = EngineServer.start(
        settings: local,
        routes: const [
          EngineRoute(methods: ['GET'], pattern: '/todos/<id>'),
        ],
        onRequest: (request) {
          methods.add(request.head.method);
          request.respond(200, body: utf8.encode('hello'));
        },
      );
      final reply = await send(server: server, method: 'HEAD', path: '/todos/1');
      final status = reply.status;
      final headers = reply.headers;
      final body = reply.body;
      expect(status, 200);
      expect(headers['content-length'], '5');
      expect(body, isEmpty);
      expect(methods, ['HEAD']);
    },
  );
}
