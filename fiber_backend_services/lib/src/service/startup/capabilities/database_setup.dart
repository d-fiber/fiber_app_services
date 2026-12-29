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

import 'package:fiber_backend_services/src/database/database_capability.dart';
import 'package:fiber_backend_services/src/database/realtime/table_realtime.dart';
import 'package:fiber_backend_services/src/database/table/field/field.dart';
import 'package:fiber_backend_services/src/service/startup/capabilities/capability.dart';
import 'package:fiber_backend_services/src/types/models/json_model.dart';
import 'package:fiber_observable/fiber_observable.dart';
import 'package:meta/meta.dart';

/// The database, which every server initializes, and whose reactions start once
/// it has migrated.
///
/// It initializes Postgres with `DATABASE_URL` and the variables that go with
/// it, each optional: `DATABASE_CA_CERT`, `DATABASE_ENCRYPTION_KEYS`,
/// `DATABASE_SEARCH_KEY`, `DATABASE_READ_URL` and `DATABASE_DIRECT_URL`,
/// its pool divided among the isolates, then starts the realtime of each
/// table of the project in the engine ([TableRealtime.initialize]), and lets
/// go of them with the database.
@internal
final class DatabaseSetup implements Capability {
  /// The realtimes of the tables of the project.
  final List<TableRealtime<JsonModel, Where<Object?>>> realtimes;

  /// The setup of the database, with the [realtimes] of the project.
  const DatabaseSetup({this.realtimes = const []});

  @override
  String get name => 'database';

  @override
  Observable<bool> get isInitialized => DatabaseCapability.isInitialized;

  @override
  Future<void> initialize(CapabilitySetup setup) async {
    final environment = setup.environment;
    await DatabaseCapability.initialize(
      environment.get<String>('DATABASE_URL'),
      certificateAuthority: environment.get<String?>('DATABASE_CA_CERT'),
      encryptionKeys: environment.get<String?>('DATABASE_ENCRYPTION_KEYS'),
      searchKey: environment.get<String?>('DATABASE_SEARCH_KEY'),
      readUrl: environment.get<String?>('DATABASE_READ_URL'),
      directUrl: environment.get<String?>('DATABASE_DIRECT_URL'),
      sharedBy: setup.isolates,
    );
    await TableRealtime.initialize(realtimes);
  }

  @override
  void start() => DatabaseCapability.start();

  @override
  Future<void> dispose() async {
    await DatabaseCapability.dispose();
    TableRealtime.dispose();
  }
}
