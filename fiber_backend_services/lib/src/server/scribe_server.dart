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

import 'package:fiber_backend_services/backend.dart';
import 'package:fiber_backend_services/registry.dart' show ProjectCapabilities, ServicesStartup;

import 'package:fiber_backend_services/src/http/routing/pipeline.dart';
import 'package:fiber_backend_services/src/http/runtime.dart';
import 'package:fiber_backend_services/src/server/server_mode.dart';
import 'package:fiber_observable/fiber_observable.dart';
import 'package:meta/meta.dart';

/// The server of a scribe project: what is initialized before it listens, the
/// routes it serves, and how it starts, stops and reloads.
///
/// Every project starts the same way, and only a few things differ from one
/// project to the next: its environment file, its services, its [initialize]
/// and its routes. The fixed part lives here, written and tested once, and
/// `scribe dev` and `scribe build` generate a subclass, `App` in
/// `.scribe/app.dart` or `build/bin/app.dart`, that overrides only what the
/// project declares.
///
/// [run] sets the [Environment], the variables of [fileVariables] under those
/// of the process, takes the port from `PORT`, sets the level and the format of
/// the log from `LOG_LEVEL` and `LOG_FORMAT` before any line is written, then
/// calls [initializeServices], the `Services.initialize()` of the services of
/// the project, which initializes the capabilities the environment configures,
/// Valkey, Postgres, the mail, the SMS, the storage, `auth`, the queues and the
/// crons, migrates the database and creates the services. It then calls
/// [initialize] and hands over to its [ServerMode]. Once `auth` is initialized, the routes
/// run behind its authentication, which proves the bearer of an access token.
/// The engine of scribe serves it: it routes each request by the table
/// of [scribeRoutes], gives CORS for the origins of `CORS_ORIGINS`, the
/// security headers and the deadline of each route, and answers what no route
/// serves with the JSON of its refusals. A file is served by a route, or stored
/// in the bucket, whose public objects are read from `PUBLIC_BUCKET_URL`. Ahead
/// of the routes, the server answers its health probes under `/_health` and, to
/// the bearer of `METRICS_TOKEN`, the metrics of the whole process on
/// `/_metrics`. A variable that is missing or unusable, such as a certificate
/// that is not PEM or a key that is not 32 bytes, or a service that does not
/// answer, stops it before it listens with a `ConfigurationError` or a
/// [StateError] that names the variable and never quotes its value.
///
/// [ProductionMode] serves on several isolates, one per core unless
/// `ISOLATES` says otherwise. Each isolate initializes every service for itself
/// and runs [initialize], as one more instance of the server would, since static
/// state, such as the pools, the registered models or what [initialize] sets,
/// belongs to one isolate. A subclass is therefore sent to each isolate as
/// it is: its fields, if it has any, must be values an isolate can send.
///
/// A subclass overrides [routes], and whichever of the other members its
/// project declares; the defaults declare nothing.
///
/// ```dart
/// final class App extends ScribeServer {
///   const App();
///
///   @override
///   Map<String, String> get fileVariables => {'VALKEY_URL': '...'};
///
///   @override
///   Handler routes() => RouteTable([ScribeRoute(pattern: '/', endpoints: Endpoints([Welcome()]))]).call;
/// }
///
/// Future<void> main() => const App().run(const ProductionMode());
/// ```
abstract base class ScribeServer {
  /// A server, which holds no state of its own.
  const ScribeServer();

  /// The variables of the `.env` of the project, which `scribe dev` writes
  /// into the server it generates and a variable of the process overrides.
  ///
  /// Empty by default and in a production build, so the server reads the
  /// process alone.
  Map<String, String> get fileVariables => const {};

  /// Initializes the capabilities and starts the services of the project, once
  /// in each isolate, before [initialize], for a process of [isolates] isolates.
  ///
  /// The generated server calls the `Services.initialize(isolates:)` that
  /// `scribe generate` writes in the services of the project, which initializes the
  /// capabilities the environment configures with what the project declares,
  /// registers its models and its migrations, migrates the database, creates
  /// the services, then starts the queues and the crons. The default initializes
  /// the capabilities of a project that declares none, Valkey and Postgres,
  /// and creates no service. The server releases them once it stopped
  /// serving.
  Future<void> initializeServices({required int isolates}) => ServicesStartup.initialize(
    createServices: _nothing,
    disposeServices: _nothing,
    capabilities: const ProjectCapabilities(),
    isolates: isolates,
  );

  /// Registers the `fromJson` of every model the routes and the queues
  /// decode, again, on each hot reload of the development server, so that a
  /// changed `fromJson` takes effect without a restart.
  ///
  /// [initializeServices] registers them the first time.
  void registerModels() {}

  /// The setup of the project's `main.dart`, run once in each isolate with
  /// the [address] and [port] the server will listen on.
  ///
  /// The server calls it, a project never does: the generated server
  /// overrides it to call the `init` of `main.dart`. The capabilities are
  /// initialized and the services created, so it may send an
  /// email, read a file or call a service. What it registers, a callback or a
  /// family, lives in the isolate that ran it, so each isolate of a
  /// production server runs it; a write that must happen once per deployment
  /// belongs in a migration, which runs once whatever the number of
  /// isolates.
  Future<void> initialize({required InternetAddress address, required int port}) async {}

  /// Whether [initialize] completed in this isolate. A server lives as long
  /// as its isolate, so it never turns `false` again.
  Observable<bool> get isInitialized => _flagOf(this).observable();

  /// The flat routes of `backend/lib/`, one [ScribeRoute] per file, which the
  /// generated server returns from its `buildRoutes()`, or null, the
  /// default, for a server whose [routes] is written by hand.
  ///
  /// The engine routes a request by itself, so it takes this list as its
  /// table, one route per method of each file with the bounds of its
  /// class, and hands each request to the handler of its route without
  /// matching it again in Dart. A server that gives none is served through
  /// one handler for every request, [routes], which the engine reaches for
  /// every path its table does not hold.
  List<ScribeRoute>? scribeRoutes() => null;

  /// The handler of `backend/lib/`: the global middleware around a router that
  /// mounts each folder.
  ///
  /// It is built once each time the server starts listening, never per
  /// request; the per-request scope is set around it by this class. The
  /// generated server serves [scribeRoutes] instead, and keeps this one for
  /// a test that calls the routes in memory.
  Handler routes();

  /// Initializes every service, then serves in [mode] until the process ends.
  ///
  /// The settings of the engine are checked first, so that a
  /// `MAX_CONCURRENT_REQUESTS` out of bounds, or a `CORS_ORIGINS` that is
  /// not a list of origins, stops the server with a `ConfigurationError`
  /// that names the variable, before a service starts or a migration runs.
  Future<void> run(ServerMode mode) => runServer(server: this, mode: mode);

  /// Creates or releases nothing, for a server without services.
  static Future<void> _nothing() async {}
}

/// The [ScribeServer.isInitialized] of each server. A server is a
/// constant, so the flag lives beside it rather than in a field.
final Expando<ObservableBoolean> _initializedFlags = Expando('isInitialized');

ObservableBoolean _flagOf(ScribeServer server) => _initializedFlags[server] ??= ObservableBoolean();

/// Turns the [ScribeServer.isInitialized] of [server] `true`, once its
/// [ScribeServer.initialize] completed.
@internal
void markServerInitialized(ScribeServer server) => _flagOf(server).set(true);
