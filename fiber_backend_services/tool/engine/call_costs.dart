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

/// The time each call across the boundary of the engine takes, from Dart,
/// in nanoseconds per call.
///
/// A change to the bindings is judged on what it costs per call, and a load
/// test on a shared machine moves by more than that from one run to the
/// next: this program calls the native functions alone, each two million
/// times after a warm-up, against a server with nothing to answer, so that
/// every call takes the path that finds no request and returns. Its
/// figures are those of the boundary and of a lookup in the bridge, not
/// those of serving a request, which the load bench measures.
///
/// It runs compiled, since the JIT of `dart run` does not inline a leaf
/// call the same way.
///
/// ```sh
/// dart build cli -t tool/engine/call_costs.dart
/// build/cli/macos_arm64/bundle/bin/call_costs
/// ```
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:fiber_backend_services/src/engine/engine.dart';
import 'package:fiber_backend_services/src/engine/kit.dart';
import 'package:fiber_backend_services/src/engine/native.dart';

/// How many times each call is timed, after as many warm-up calls as a
/// tenth of it.
const calls = 2000000;

/// A request number no request of the server holds.
const unknownRequest = 424242;

/// Times each call, three rounds of each, and prints its cost.
Future<void> main() async {
  final server = EngineServer.start(
    settings: const EngineSettings(
      address: '127.0.0.1',
      port: 0,
      isAccessLogged: false,
    ),
    routes: const [
      EngineRoute(methods: ['GET'], pattern: '/todos/<id>'),
    ],
    onRequest: (request) => request.respond(204),
  );
  final native = Pointer<Void>.fromAddress(server.address);
  final headers = Uint8List(40);
  final body = Uint8List(200);
  final message = Uint8List(64);
  final length = malloc<IntPtr>();
  final hashed = utf8.encode('a' * 64);
  final costs = <String, void Function()>{
    'engine_abi_version': engineAbiVersion,
    'engine_respond, 40 bytes of headers and 200 of body': () => engineRespond(
      native,
      unknownRequest,
      200,
      headers.address,
      headers.length,
      body.address,
      body.length,
      0,
    ),
    'engine_socket_send, 64 bytes': () => engineSocketSend(
      native,
      unknownRequest,
      1,
      message.address,
      message.length,
    ),
    'engine_worker_take, nothing waiting': () => engineWorkerTake(native, 1, length),
    'sha256Hex through engine_call, 64 bytes': () => sha256Hex(hashed),
  };
  for (var round = 1; round <= 3; round++) {
    for (final MapEntry(key: name, value: call) in costs.entries) {
      stdout.writeln('$name: ${timed(call).toStringAsFixed(1)} ns per call');
    }
  }
  malloc.free(length);
  await server.shutdown(grace: Duration.zero);
}

/// The nanoseconds [call] takes on average over [calls] calls, after a
/// warm-up of a tenth of them.
double timed(void Function() call) {
  for (var index = 0; index < calls ~/ 10; index++) {
    call();
  }
  final stopwatch = Stopwatch()..start();
  for (var index = 0; index < calls; index++) {
    call();
  }
  return stopwatch.elapsedMicroseconds * 1000 / calls;
}
