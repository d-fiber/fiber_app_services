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

/// The engine of fiber_scribe_core, served from Dart: a server in Rust that
/// listens, reads every request, routes it and applies the protections
/// every route needs, and hands Dart only what the route itself does.
///
/// Start with `EngineServer.start`, given the `EngineSettings` of the
/// deployment, the `EngineRoute`s and the function that answers each
/// `EngineRequest`.
///
/// ```dart
/// import 'dart:convert';
///
/// import 'package:fiber_backend_services/src/engine/engine.dart';
///
/// void main() {
///   EngineServer.start(
///     settings: const EngineSettings(port: 8080),
///     routes: const [EngineRoute(methods: ['GET'], pattern: '/hello/<name>')],
///     onRequest: (request) => request.respond(
///       200,
///       body: utf8.encode('Hello, ${request.head.params['name']}'),
///     ),
///   );
/// }
/// ```
library;

export 'package:fiber_backend_services/src/engine/protection/trusted_origin.dart' show trustedOrigin;
export 'package:fiber_backend_services/src/engine/routing/route_paths.dart'
    show RouteMatch, RoutePaths, routePatternNames;
export 'package:fiber_backend_services/src/engine/server.dart'
    show
        BodyBound,
        BodyErrorReason,
        EngineAnswer,
        EngineBodyError,
        EngineBodySink,
        EngineClosedError,
        EngineRequest,
        EngineRoute,
        EngineServer,
        EngineSettings,
        EngineSocket,
        EngineSocketOptions,
        EngineStartError,
        EngineStatus,
        EngineTls,
        EngineWorker;
export 'package:fiber_backend_services/src/engine/web_socket/opening_rules.dart'
    show WebSocketOpening, checkWebSocketHandshake, webSocketOriginAdmitted, webSocketProtocol;
export 'package:fiber_backend_services/src/engine/wire.dart' show Close, HeaderField, LogLevel, LogRecord, RequestHead;
