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

/// A server of the engine that answers `GET /todos/<id>` from several
/// isolates, for the test that compiles it natively and for the bench.
///
/// A stall between the engine and the Dart VM shows only in a native
/// build, where a leaf call that waits keeps the VM from reaching a
/// safepoint; `dart test` runs in the JIT, where it does not show. So the
/// test compiles this file with `dart build cli` and sends it a burst.
///
/// It prints the port it listens on, then serves until its standard input
/// closes.
///
/// ```sh
/// dart build cli -t tool/engine/burst_server.dart
/// build/cli/macos_arm64/bundle/bin/burst_server 4
/// ```
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:fiber_backend_services/src/engine/engine.dart';

/// Serves on as many isolates as the first argument says, one by default.
Future<void> main(List<String> arguments) async {
  final isolates = arguments.isEmpty ? 1 : int.parse(arguments.first);
  final server = EngineServer.start(
    settings: const EngineSettings(
      address: '127.0.0.1',
      port: 0,
      isAccessLogged: false,
    ),
    routes: const [
      EngineRoute(methods: ['GET'], pattern: '/todos/<id>'),
    ],
    onRequest: answer,
  );
  final stops = <SendPort>[];
  for (var index = 1; index < isolates; index++) {
    final ready = ReceivePort();
    await Isolate.spawn(attach, AttachStart(address: server.address, ready: ready.sendPort));
    stops.add(await ready.first as SendPort);
  }
  stdout.writeln(server.port);
  await stdin.drain<void>();
  for (final stop in stops) {
    stop.send(null);
  }
  await server.shutdown(grace: const Duration(seconds: 1));
}

/// Answers a todo as JSON, with enough of a list to make work for the
/// garbage collector.
void answer(EngineRequest request) => request.respond(
  200,
  headers: const [HeaderField(name: 'content-type', value: 'application/json')],
  body: utf8.encode(
    jsonEncode({
      'id': request.head.params['id'],
      'tags': [for (var index = 0; index < 20; index++) 'tag $index'],
    }),
  ),
);

/// What an isolate needs to attach to the server: its [address] and the
/// port the isolate hands back the port that stops it on.
final class AttachStart {
  /// The address of the server.
  final int address;

  /// The port the isolate sends the port that stops it to.
  final SendPort ready;

  /// The start of an isolate on the server at [address], ready on [ready].
  const AttachStart({required this.address, required this.ready});
}

/// Attaches the isolate it runs on to the server at the address of
/// [start], and hands back the port that stops it.
void attach(AttachStart start) {
  final ready = start.ready;
  final worker = EngineWorker.attach(address: start.address, onRequest: answer);
  final stop = ReceivePort();
  stop.first.then((_) {
    worker.close();
    stop.close();
  });
  ready.send(stop.sendPort);
}
