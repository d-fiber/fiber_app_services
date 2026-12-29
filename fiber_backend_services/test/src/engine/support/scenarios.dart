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

/// The programs the lifecycle tests run in a process of their own, one
/// scenario each, named by the first argument.
///
/// A use of the native server after it was freed shows only as a crash,
/// and an error a route throws outside a guarded zone ends the process,
/// so neither can be watched from inside the test runner. Each scenario
/// prints one line per outcome on its standard output, then exits 0.
///
/// ```sh
/// MallocScribble=1 dart run test/src/engine/support/scenarios.dart after-shutdown
/// ```
library;

import 'dart:async';
import 'dart:io';

import 'package:fiber_backend_services/src/engine/engine.dart';

/// The settings of a scenario server: the loopback, a free port, no
/// access record.
const _local = EngineSettings(address: '127.0.0.1', port: 0, isAccessLogged: false);

/// Runs the scenario the first of [arguments] names.
Future<void> main(List<String> arguments) async {
  switch (arguments.first) {
    case 'after-shutdown':
      await afterShutdown();
    case 'route-throws':
      await routeThrows();
  }
  exit(0);
}

/// Holds an answer, a streamed body and a socket across a shutdown, then
/// uses each once the server is freed, and closes a second worker twice.
Future<void> afterShutdown() async {
  final release = Completer<void>();
  final arrived = Completer<void>();
  var held = 0;
  void hold() {
    if (++held == 3) arrived.complete();
  }

  final server = EngineServer.start(
    settings: _local,
    routes: const [
      EngineRoute(methods: ['GET'], pattern: '/respond'),
      EngineRoute(methods: ['GET'], pattern: '/stream'),
      EngineRoute(methods: [], pattern: '/socket', socket: EngineSocketOptions()),
    ],
    onRequest: (request) async {
      switch (request.head.path) {
        case '/respond':
          hold();
          await release.future;
          stdout.writeln('respond ${request.respond(200).name}');
        case '/stream':
          final sink = request.respondStream(200)!;
          hold();
          await release.future;
          try {
            await sink.add([1, 2, 3]);
            stdout.writeln('add written');
          } on EngineClosedError {
            stdout.writeln('add EngineClosedError');
          }
          await sink.close();
        case '/socket':
          final socket = request.acceptWebSocket()!;
          hold();
          await release.future;
          stdout.writeln('send ${socket.send('late').name}');
          socket.close();
      }
    },
  );
  final client = HttpClient();
  unawaited(_ignored(client.get('127.0.0.1', server.port, '/respond')));
  unawaited(_ignored(client.get('127.0.0.1', server.port, '/stream')));
  unawaited(
    _ignored(WebSocket.connect('ws://127.0.0.1:${server.port}/socket')),
  );
  await arrived.future;
  final extra = EngineWorker.attach(address: server.address, onRequest: (_) {});
  await server.shutdown(grace: Duration.zero);
  extra
    ..close()
    ..close();
  stdout.writeln('closed twice');
  release.complete();
  await Future<void>.delayed(const Duration(milliseconds: 100));
  _refused(name: 'metrics', read: server.metrics);
  _refused(name: 'address', read: () => server.address);
  client.close(force: true);
}

/// Calls [read] and prints, under [name], whether it gave a value or the
/// type of what it threw.
void _refused({required String name, required Object Function() read}) {
  try {
    read();
    stdout.writeln('$name read');
  } on Object catch (error) {
    stdout.writeln('$name ${error.runtimeType}');
  }
}

/// Serves a route that throws, outside any guarded zone, sends it two
/// requests and prints the status of each.
Future<void> routeThrows() async {
  final server = EngineServer.start(
    settings: _local,
    routes: const [
      EngineRoute(methods: ['GET'], pattern: '/'),
    ],
    onRequest: (_) => throw StateError('the route failed'),
  );
  final client = HttpClient();
  for (var attempt = 0; attempt < 2; attempt++) {
    final request = await client.get('127.0.0.1', server.port, '/');
    final response = await request.close();
    await response.drain<void>();
    stdout.writeln('status ${response.statusCode}');
  }
  client.close(force: true);
  await server.shutdown(grace: Duration.zero);
}

/// Waits for [future] and the answer it leads to, ignoring a failure: the
/// client side of a held request fails once the server stops.
Future<void> _ignored(Future<Object?> future) async {
  try {
    final value = await future;
    if (value is HttpClientRequest) await (await value.close()).drain<void>();
  } on Object {
    return;
  }
}
