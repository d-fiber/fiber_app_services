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

@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import '../../support/executable.dart';

void main() {
  test(
    'a native build serves a burst on four isolates without a stall',
    () async {
      final burstServer = await buildExecutable('tool/engine/burst_server.dart');
      final server = await Process.start(
        burstServer,
        ['4'],
      );
      addTearDown(server.kill);
      final port = int.parse(
        await server.stdout.transform(utf8.decoder).transform(const LineSplitter()).first,
      );
      final answered = await Future.wait([
        for (var connection = 0; connection < 64; connection++) _pipeline(port, 2000),
      ]).timeout(const Duration(seconds: 90));
      expect(answered, everyElement(2000));
      await server.stdin.close();
      expect(await server.exitCode.timeout(const Duration(seconds: 10)), 0);
    },
  );
}

/// Sends [count] pipelined requests on one connection to [port], and gives
/// how many answers 200 came back, closing the connection at the last.
///
/// Pipelining keeps the connection full without waiting for each answer,
/// which loads the server as hard as a native load generator would.
Future<int> _pipeline(int port, int count) async {
  final socket = await Socket.connect('127.0.0.1', port);
  final request = utf8.encode(
    'GET /todos/1 HTTP/1.1\r\nHost: localhost\r\n\r\n',
  );
  socket.add([for (var index = 0; index < count; index++) ...request]);
  final marker = utf8.encode('HTTP/1.1 200');
  var answered = 0;
  var matched = 0;
  await for (final chunk in socket) {
    for (final byte in chunk) {
      matched = byte == marker[matched] ? matched + 1 : (byte == marker[0] ? 1 : 0);
      if (matched == marker.length) {
        answered++;
        matched = 0;
      }
    }
    if (answered == count) break;
  }
  socket.destroy();
  return answered;
}
