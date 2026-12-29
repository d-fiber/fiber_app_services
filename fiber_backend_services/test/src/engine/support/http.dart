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

/// The harness the server tests share: the settings of a server on a free
/// port of the loopback, and a client that sends one request and reads its
/// whole answer.
library;

import 'dart:convert';
import 'dart:io';

import 'package:fiber_backend_services/src/engine/engine.dart';

/// The settings of a test server: the loopback, a free port, no access
/// record, so a test reads only the lines it causes.
const local = EngineSettings(address: '127.0.0.1', port: 0, isAccessLogged: false);

/// The answer of a request `send` made: its status, its headers, several
/// values joined by commas, and its body as text.
final class Sent {
  final int status;
  final Map<String, String> headers;
  final String body;

  const Sent({required this.status, required this.headers, required this.body});
}

/// Sends [method] on [path] to [server], with [headers] and [body], and
/// gives the status, the headers joined by `, `, and the body as text.
Future<Sent> send({
  required EngineServer server,
  required String method,
  required String path,
  List<int>? body,
  Map<String, String> headers = const {},
}) async {
  final client = HttpClient();
  try {
    final request = await client.open(method, '127.0.0.1', server.port, path);
    headers.forEach(request.headers.set);
    if (body != null) {
      request
        ..contentLength = body.length
        ..add(body);
    }
    final response = await request.close();
    final text = await utf8.decodeStream(response);
    final kept = <String, String>{};
    response.headers.forEach((name, values) => kept[name] = values.join(', '));
    return Sent(status: response.statusCode, headers: kept, body: text);
  } finally {
    client.close(force: true);
  }
}
