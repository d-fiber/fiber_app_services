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

/// The harness the Valkey tests share: the address of the live server, a
/// client on it that closes with the test, and a port nobody answers on.
library;

import 'dart:io';

import 'package:fiber_backend_services/src/engine/services.dart';
import 'package:test/test.dart';

/// The address of the live Valkey the tests write to, read from
/// `VALKEY_TEST_URL`.
///
/// Throws a [StateError] when the variable is not set, so a test that needs
/// the server fails instead of being skipped.
String get valkeyTestUrl => Platform.environment['VALKEY_TEST_URL'] ?? (throw StateError('VALKEY_TEST_URL is not set'));

/// A client on the live Valkey, closed when the current test ends.
Future<ValkeyClient> live() async {
  final client = await ValkeyClient.initialize(ValkeyUrl.parse(raw: valkeyTestUrl));
  addTearDown(client.dispose);
  return client;
}

/// A port of the loopback that was free a moment ago, so a client sent
/// there finds nobody to answer it.
Future<int> freePort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}
