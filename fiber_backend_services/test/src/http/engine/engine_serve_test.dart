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

import 'package:fiber_backend_services/src/engine/engine.dart' as engine;
import 'package:fiber_backend_services/src/http/runtime.dart';
import 'package:fiber_backend_services/src/server/engine_table.dart';
import 'package:test/test.dart';

const _settings = engine.EngineSettings(
  address: '127.0.0.1',
  port: 0,
  isAccessLogged: false,
);

final class _Reply extends Get<void> {
  final String body;
  @override
  final int maxBodyBytes;

  _Reply({required this.body, this.maxBodyBytes = 1024});

  @override
  Result call(RequestContext<void> context) => Ok(value: body);
}

final class _Slow extends Get<void> {
  final Duration delay;
  @override
  final Duration? deadline;
  final Duration _bodyTimeout;

  _Slow({required this.delay, required this.deadline, Duration? bodyTimeout})
    : _bodyTimeout = bodyTimeout ?? Request.defaultBodyTimeout;

  @override
  Duration get bodyTimeout => _bodyTimeout;

  @override
  Future<Result<String>> call(RequestContext<void> context) async {
    await Future<void>.delayed(delay);
    return const Ok(value: 'done');
  }
}

engine.EngineRoute _routeOf(Endpoint<void> endpoint) =>
    engineRoutesOf(ScribeRoute(pattern: '/', endpoints: Endpoints([endpoint]))).single;

EngineTable _table({required String body, int maxBodyBytes = 1024}) {
  final table = engineTableOf(
    routes: [
      ScribeRoute(
        pattern: '/',
        endpoints: Endpoints([_Reply(body: body, maxBodyBytes: maxBodyBytes)]),
      ),
    ],
    wrap: (handler) => handler,
  );
  return EngineTable(
    routes: table.routes,
    dispatch: EngineDispatch(handlers: table.handlers),
  );
}

EngineHttpServer _start(String body) {
  final table = _table(body: body);
  final routes = table.routes;
  final dispatch = table.dispatch;
  final server = startEngine(
    settings: _settings,
    routes: routes,
    dispatch: dispatch,
    address: InternetAddress.loopbackIPv4,
  );
  addTearDown(() => server.close(force: true));
  return server;
}

Future<String> _get({required HttpClient client, required int port}) async {
  final response = await (await client.get('127.0.0.1', port, '/')).close();
  return utf8.decodeStream(response);
}

final class _Named extends Get<void> {
  final List<String> reached;

  _Named(this.reached);

  @override
  Result call(RequestContext<void> context) {
    reached.add(context.param('name'));
    return Ok(value: context.param('name'));
  }
}

Future<String> _statusLine({required int port, required String path}) async {
  final socket = await Socket.connect('127.0.0.1', port);
  socket.write(
    'GET $path HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n',
  );
  final answer = await utf8.decodeStream(socket);
  return answer.substring(0, answer.indexOf('\r\n'));
}

void main() {
  late HttpClient client;

  setUp(() {
    client = HttpClient();
    addTearDown(() => client.close(force: true));
  });

  test('swapHandlers serves the new handlers of the same table on the '
      'engine already running', () async {
    final server = _start('old');
    expect(await _get(client: client, port: server.port), 'old');
    final table = _table(body: 'new');
    final routes = table.routes;
    final dispatch = table.dispatch;

    final isSwapped = server.swapHandlers(
      settings: _settings,
      routes: routes,
      dispatch: dispatch,
    );

    expect(isSwapped, isTrue);
    expect(await _get(client: client, port: server.port), 'new');
  });

  test('swapHandlers keeps the old handlers when a bound of a route '
      'changed', () async {
    final server = _start('old');
    final table = _table(body: 'new', maxBodyBytes: 2048);
    final routes = table.routes;
    final dispatch = table.dispatch;

    final isSwapped = server.swapHandlers(
      settings: _settings,
      routes: routes,
      dispatch: dispatch,
    );

    expect(isSwapped, isFalse, reason: 'the engine reads its bounds once');
    expect(await _get(client: client, port: server.port), 'old');
  });

  test('swapHandlers keeps the old handlers when a setting changed', () async {
    final server = _start('old');
    final table = _table(body: 'new');
    final routes = table.routes;
    final dispatch = table.dispatch;

    final isSwapped = server.swapHandlers(
      settings: const engine.EngineSettings(
        address: '127.0.0.1',
        port: 0,
        isAccessLogged: false,
        corsOrigins: ['https://app.example'],
      ),
      routes: routes,
      dispatch: dispatch,
    );

    expect(isSwapped, isFalse);
    expect(await _get(client: client, port: server.port), 'old');
  });

  test('swapHandlers keeps the old handlers when a route is added', () async {
    final server = _start('old');
    final table = _table(body: 'new');
    final routes = table.routes;
    final dispatch = table.dispatch;

    final isSwapped = server.swapHandlers(
      settings: _settings,
      routes: [
        ...routes,
        const engine.EngineRoute(methods: ['GET'], pattern: '/added'),
      ],
      dispatch: dispatch,
    );

    expect(isSwapped, isFalse);
    expect(await _get(client: client, port: server.port), 'old');
  });

  test('gives a route the deadline its class sets', () {
    expect(
      _routeOf(_Slow(delay: Duration.zero, deadline: const Duration(minutes: 2))).deadline,
      const Duration(minutes: 2),
    );
    expect(
      _routeOf(_Slow(delay: Duration.zero, deadline: const Duration(seconds: 1))).deadline,
      const Duration(seconds: 1),
    );
  });

  test('gives a route that sets no deadline thirty seconds, raised to its '
      'body timeout', () {
    expect(
      _routeOf(_Slow(delay: Duration.zero, deadline: null)).deadline,
      defaultRequestDeadline,
    );
    expect(
      _routeOf(
        _Slow(delay: Duration.zero, deadline: null, bodyTimeout: const Duration(minutes: 5)),
      ).deadline,
      const Duration(minutes: 5),
    );
  });

  test(
    'refuses a route whose deadline is not positive',
    () => expect(
      () => Endpoints([_Slow(delay: Duration.zero, deadline: Duration.zero)]),
      throwsArgumentError,
    ),
  );

  test('answers 503 to a route that outlives its deadline', () async {
    final table = engineTableOf(
      routes: [
        ScribeRoute(
          pattern: '/',
          endpoints: Endpoints([
            _Slow(delay: const Duration(seconds: 2), deadline: const Duration(milliseconds: 50)),
          ]),
        ),
      ],
      wrap: (handler) => handler,
    );
    final routes = table.routes;
    final handlers = table.handlers;
    final server = startEngine(
      settings: _settings,
      routes: routes,
      dispatch: EngineDispatch(handlers: handlers),
      address: InternetAddress.loopbackIPv4,
    );
    addTearDown(() => server.close(force: true));

    final response = await (await client.get(
      '127.0.0.1',
      server.port,
      '/',
    )).close();
    await response.drain<void>();

    expect(response.statusCode, HttpStatus.serviceUnavailable);
  });

  test('refuses a path with a dot segment before any handler, so the '
      'path it reads is the one the engine routed', () async {
    final reached = <String>[];
    final guarded = <String>[];
    final table = engineTableOf(
      routes: [
        ScribeRoute(pattern: '/admin/<name>', endpoints: Endpoints([_Named(reached)])),
      ],
      wrap: (handler) => (context) {
        guarded.add(context.request.uri.path);
        return handler(context);
      },
    );
    final routes = table.routes;
    final handlers = table.handlers;
    final server = startEngine(
      settings: _settings,
      routes: routes,
      dispatch: EngineDispatch(handlers: handlers),
      address: InternetAddress.loopbackIPv4,
    );
    addTearDown(() => server.close(force: true));

    for (final path in [
      '/admin/..',
      '/admin/.',
      '/admin/%2e%2e',
      '/admin/%2E',
      '/admin/.%2e',
      '/admin/%2e.',
    ]) {
      expect(
        await _statusLine(port: server.port, path: path),
        'HTTP/1.1 400 Bad Request',
        reason: path,
      );
    }
    for (final path in [
      '/admin/x',
      '/admin/..x',
      '/admin/.env',
      '/admin/a.b',
    ]) {
      expect(
        await _statusLine(port: server.port, path: path),
        'HTTP/1.1 200 OK',
        reason: path,
      );
    }

    expect(reached, ['x', '..x', '.env', 'a.b']);
    expect(guarded, ['/admin/x', '/admin/..x', '/admin/.env', '/admin/a.b']);
  });
}
