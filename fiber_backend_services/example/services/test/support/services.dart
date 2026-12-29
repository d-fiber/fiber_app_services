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

import 'dart:io';
import 'dart:math';

import 'package:fiber_backend_services/fiber_backend_services.dart';
import 'package:fiber_backend_services/testing.dart';
import 'package:services_example_services/gen/services.dart';

const System _system = System.trusted('test:services_example');

/// Starts the services of the example once for the tests of a file, on the
/// stack of `dev/compose.yaml`, and disposes of them at the end.
///
/// The database is a schema of its own, dropped afterwards, migrated by
/// `services/migrations/`; the cache, the queue and the realtime families
/// run on Valkey and the bucket on S3. The mail and the SMS are caught by
/// the fakes each test turns on.
void useExampleServices() {
  late String url;
  late String schema;
  setUpAll(() async {
    url = _variable('DATABASE_TEST_URL');
    schema = 'example_${Random.secure().nextInt(1 << 32).toRadixString(36)}';
    await _onDatabase(url: url, sql: 'CREATE SCHEMA $schema');
    Environment.current = Environment({
      'DATABASE_URL': '$url${url.contains('?') ? '&' : '?'}schema=$schema',
      'DATABASE_ENCRYPTION_KEYS': 'key1:c2VydmljZXMtZXhhbXBsZS10ZXN0LWtleS0zMi1ieXQ=',
      'VALKEY_URL': _variable('VALKEY_TEST_URL'),
      'QUEUE_URL': _variable('VALKEY_TEST_URL'),
      'BUCKET_URL': _variable('S3_TEST_URL'),
      'SESSION_SECRET': 'the-session-secret-of-the-example-tests',
      'TOKEN_SECRET': 'the-token-secret-of-the-example-tests!!',
      'PUBLIC_URL': 'https://todos.example.com',
    });
    await Services.initialize(migrations: 'migrations');
  });
  tearDownAll(() async {
    await Services.dispose();
    await _onDatabase(url: url, sql: 'DROP SCHEMA $schema CASCADE');
  });
}

/// The variable [name] of the process, which `dev/compose.yaml` and the CI
/// set, or a [StateError] that says to set it.
String _variable(String name) => switch (Platform.environment[name]) {
  final String value when value.isNotEmpty => value,
  _ => throw StateError('$name is not set: start dev/compose.yaml and export the variables of CONTRIBUTING.md.'),
};

/// Runs [sql] on the database [url], outside the services.
Future<void> _onDatabase({required String url, required String sql}) async {
  await DatabaseCapability.initialize(url);
  try {
    await DatabaseCapability.unscopedSql(system: _system, sql: sql);
  } finally {
    await DatabaseCapability.dispose();
  }
}
