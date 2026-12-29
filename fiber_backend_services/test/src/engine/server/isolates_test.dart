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
import 'dart:isolate';

import 'package:fiber_backend_services/src/engine/engine.dart';
import 'package:test/test.dart';

import '../support/http.dart';

void main() {
  late EngineServer server;

  tearDown(() => server.shutdown(grace: const Duration(seconds: 1)));

  test('several isolates share a burst of requests without a stall', () async {
    server = EngineServer.start(
      settings: local,
      routes: const [
        EngineRoute(methods: ['GET'], pattern: '/todos/<id>'),
      ],
      onRequest: _answerTodo,
    );
    final address = server.address;
    final exits = <ReceivePort>[];
    final stops = <SendPort>[];
    for (var index = 0; index < 3; index++) {
      final ready = ReceivePort();
      final exit = ReceivePort();
      exits.add(exit);
      await Isolate.spawn(
        _attachWorker,
        _WorkerStart(address: address, ready: ready.sendPort),
        onExit: exit.sendPort,
      );
      stops.add(await ready.first as SendPort);
    }
    final client = HttpClient()..maxConnectionsPerHost = 64;
    addTearDown(() => client.close(force: true));
    Future<int> one(int id) async {
      final request = await client.get('127.0.0.1', server.port, '/todos/$id');
      final response = await request.close();
      await response.drain<void>();
      return response.statusCode;
    }

    final statuses = await Future.wait([
      for (var id = 0; id < 20000; id++) one(id),
    ]).timeout(const Duration(seconds: 60));
    expect(statuses.where((status) => status != 200), isEmpty);
    for (final stop in stops) {
      stop.send(null);
    }
    for (final exit in exits) {
      await exit.first;
    }
  });

  test('answers without the worker of an isolate that ended attached', () async {
    final held = Completer<void>();
    server = EngineServer.start(
      settings: local,
      routes: const [
        EngineRoute(methods: ['GET'], pattern: '/held'),
        EngineRoute(methods: ['GET'], pattern: '/todos/<id>'),
      ],
      onRequest: (request) async {
        if (request.head.path == '/held') await held.future;
        _answerTodo(request);
      },
    );
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    Future<int> one(String path) async {
      final request = await client.get('127.0.0.1', server.port, path);
      final response = await request.close();
      await response.drain<void>();
      return response.statusCode;
    }

    final holding = one('/held');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final attached = ReceivePort();
    await Isolate.spawn(_attachThenEnd, [server.address, attached.sendPort]);
    expect(await attached.first, isTrue);
    final toEnded = await one('/todos/1');
    final afterwards = await one('/todos/2');
    held.complete();

    expect(toEnded, anyOf(200, 500));
    expect(afterwards, 200);
    expect(await holding, 200);
  });
}

void _answerTodo(EngineRequest request) => request.respond(
  200,
  headers: const [HeaderField(name: 'content-type', value: 'application/json')],
  body: utf8.encode(jsonEncode({'id': request.head.params['id']})),
);

void _attachThenEnd(List<Object> start) {
  EngineWorker.attach(address: start[0] as int, onRequest: _answerTodo);
  Isolate.exit(start[1] as SendPort, true);
}

/// The address of the server a worker attaches to, and the port it hands
/// back the port that stops it on.
final class _WorkerStart {
  final int address;
  final SendPort ready;

  const _WorkerStart({required this.address, required this.ready});
}

void _attachWorker(_WorkerStart start) {
  final ready = start.ready;
  final worker = EngineWorker.attach(address: start.address, onRequest: _answerTodo);
  final stop = ReceivePort();
  stop.first.then((_) {
    worker.close();
    stop.close();
  });
  ready.send(stop.sendPort);
}
