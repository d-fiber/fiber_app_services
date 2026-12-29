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

import 'dart:isolate';
import 'dart:math';

import 'package:fiber_backend_services/backend.dart';
import 'package:fiber_backend_services/registry.dart' show ProjectCapabilities, ServicesStartup;
import 'package:fiber_backend_services/server.dart';

final class _Ping extends JsonModel {
  /// What the sender wrote on the ping, if anything.
  final String? note;

  const _Ping({this.note});

  factory _Ping.fromJson(Map<String, Object?> json) => _Ping(note: json['note'] as String?);

  @override
  Map<String, Object?> toJson() => {'note': ?note};
}

final _ping = QueueClientBuilder<_Ping>('ping')..handle((_) async {});

final _isolate = Random.secure().nextInt(1 << 32);

List<String> _ownersBeforeProject = const [];

final class _Isolate extends Get<void> {
  @override
  Future<Result<int>> call(RequestContext<void> context) async => Ok(value: _isolate);
}

final class _Slow extends Get<void> {
  @override
  Future<Result<int>> call(RequestContext<void> context) async {
    final isFirst = Isolate.current.debugName == 'main';
    await Future<void>.delayed(Duration(seconds: isFirst ? 1 : 2));
    return Ok(value: _isolate);
  }
}

final class _State extends Get<void> {
  @override
  Future<Result<Map<String, Object?>>> call(
    RequestContext<void> context,
  ) async {
    final queues = (await QueueCapability.status()).keys.toList()..sort();
    return Ok(
      value: {
        'bucket': BucketCapability.isInitialized.value,
        'queues': queues,
      },
    );
  }
}

final class _Migrations extends Get<void> {
  @override
  Future<Result<Map<String, Object?>>> call(
    RequestContext<void> context,
  ) async => Ok(value: {'ownersBeforeProject': _ownersBeforeProject});
}

final class _Wiring extends Get<void> {
  @override
  Future<Result<Map<String, Object?>>> call(
    RequestContext<void> context,
  ) async => Ok(
    value: {
      'reconciles': _hasCron('bucket-reconcile'),
      'durableCrons': StateStore.current is PostgresStateStore,
      'cachePrefix': (CacheStore.current as ValkeyCacheStore).prefix,
    },
  );

  bool _hasCron(String name) => CronCapability.isInitialized.value && CronCapability.key(name).get() != null;
}

final class _Database extends Get<void> {
  @override
  Future<Result<Map<String, Object?>>> call(
    RequestContext<void> context,
  ) async {
    final replica = await Postgres.readSession(
      true,
    ).execute(sql: "SELECT current_setting('application_name') AS name");
    return Ok(
      value: {
        'replica': replica.single.toColumnMap()['name'],
        'encryption': ColumnKeys.isConfigured,
        'search': SearchKey.isConfigured,
      },
    );
  }
}

final _member = AuthClientBuilder('member');

final class _Auth extends Get<void> {
  @override
  Future<Result<Map<String, Object?>>> call(
    RequestContext<void> context,
  ) async => Ok(value: {'sweep': _sweeps(), 'caller': context.caller.account?.role});

  bool _sweeps() => CronCapability.isInitialized.value && CronCapability.key('auth-sweep').get() != null;
}

final class _App extends ScribeServer {
  final bool isQueueDeclared;
  final bool isRoleDeclared;
  final String? migrationOwner;

  const _App({
    required this.isQueueDeclared,
    required this.isRoleDeclared,
    this.migrationOwner,
  });

  @override
  Future<void> initializeServices({required int isolates}) => ServicesStartup.initialize(
    createServices: () async {},
    disposeServices: () async {},
    isolates: isolates,
    capabilities: ProjectCapabilities(
      queues: [if (isQueueDeclared) _ping],
      roles: [if (isRoleDeclared) _member],
      registerModels: registerModels,
      registerMigrations: _registerMigrations,
    ),
  );

  @override
  void registerModels() => Models.register<_Ping>(_Ping.fromJson);

  void _registerMigrations() {
    final owner = migrationOwner;
    if (owner == null) return;
    _ownersBeforeProject = [...Migrations.own, ...Migrations.registered.keys];
    Migrations.register(owner, [
      Migration(name: 'create_runs', sql: 'CREATE TABLE "$owner" AS SELECT 1 AS run'),
    ]);
  }

  @override
  List<ScribeRoute> scribeRoutes() => [
    ScribeRoute(pattern: '/state', endpoints: Endpoints([_State()])),
    ScribeRoute(pattern: '/migrations', endpoints: Endpoints([_Migrations()])),
    ScribeRoute(pattern: '/auth', endpoints: Endpoints([_Auth()])),
    ScribeRoute(pattern: '/database', endpoints: Endpoints([_Database()])),
    ScribeRoute(pattern: '/wiring', endpoints: Endpoints([_Wiring()])),
    ScribeRoute(pattern: '/isolate', endpoints: Endpoints([_Isolate()])),
    ScribeRoute(pattern: '/slow', endpoints: Endpoints([_Slow()])),
    ScribeRoute(pattern: '/<name>', endpoints: Endpoints([_Isolate()])),
  ];

  @override
  Handler routes() => RouteTable(scribeRoutes()).call;
}

Future<void> main(List<String> arguments) {
  final migrate = arguments.indexOf('--migrate');
  final app = _App(
    isQueueDeclared: arguments.contains('--queue'),
    isRoleDeclared: arguments.contains('--role'),
    migrationOwner: migrate < 0 ? null : arguments[migrate + 1],
  );
  return app.run(const ProductionMode());
}
