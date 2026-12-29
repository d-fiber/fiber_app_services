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

part of '../server.dart';

/// A server of the engine: Rust listens, reads and routes every request,
/// and hands Dart only what its route does.
///
/// The engine answers on its own what is the same for every route: a
/// method or a path no route answers, a burst past the cap of concurrent
/// requests, a CORS preflight, a body past its bound. A routed request
/// reaches the `onRequest` of [EngineServer.start] once, on the isolate that
/// started the server or on one that [EngineWorker.attach]ed to it, and is
/// answered through its [EngineRequest].
///
/// ```dart
/// final server = EngineServer.start(
///   settings: const EngineSettings(
///     port: 8080,
///     corsOrigins: ['https://app.example.com'],
///   ),
///   routes: const [EngineRoute(methods: ['GET'], pattern: '/hello/<name>')],
///   onRequest: (request) => request.respond(
///     200,
///     body: utf8.encode('Hello, ${request.head.params['name']}'),
///   ),
/// );
/// await server.shutdown();
/// ```
final class EngineServer {
  /// The server, as the engine holds it.
  final Pointer<Void> _server;

  /// The port the engine wakes for its lines to log.
  final RawReceivePort? _logger;

  /// The worker of the isolate that started the server.
  final EngineWorker _worker;

  /// The port the server listens on.
  final int port;

  /// The stop of the server, once [shutdown] started it.
  Future<void>? _stopped;

  /// Whether the reference of this isolate was given back, after which the
  /// server may be freed.
  var _isFreed = false;

  EngineServer._({required this._server, required this._logger, required this.port, required this._worker});

  /// Starts a server with [settings], the configuration the engine reads,
  /// serving [routes] to [onRequest], and writing its lines through
  /// [onLog].
  ///
  /// A route that throws, at once or in its future, is answered 500 at
  /// once, and the error goes to [onError], the standard error by default:
  /// the engine calls Dart back outside any zone the host set up, where an
  /// uncaught error would end the process. What [onLog] throws goes there
  /// too.
  ///
  /// [settings] holds what the deployment decides, each field left null
  /// keeping the default of the engine. [threads] sizes the runtime of the
  /// engine when it is the first server of the process. [metricsToken]
  /// is the bearer token a scrape of a route answered by
  /// [EngineAnswer.metrics] shows, at least 32 characters; without it,
  /// that route answers 404 to everyone.
  ///
  /// Throws an [EngineStartError] when the server cannot start, and before
  /// anything when the library of the engine reads another layout.
  factory EngineServer.start({
    required FutureOr<void> Function(EngineRequest request) onRequest,
    EngineSettings settings = const EngineSettings(),
    List<EngineRoute> routes = const [],
    void Function(LogRecord record)? onLog,
    void Function(Object error, StackTrace stackTrace) onError = _writeError,
    int? threads,
    String? metricsToken,
  }) {
    final version = engineAbiVersion();
    if (version != wireVersion) {
      throw EngineStartError(
        'the engine speaks layout $version, this package $wireVersion',
      );
    }
    final config = utf8.encode(
      jsonEncode({
        'server': settings.toJson(),
        'routes': routes.map((route) => route.toJson()).toList(),
        'threads': ?threads,
        'metricsToken': ?metricsToken,
      }),
    );
    var started = nullptr.cast<Void>();
    final logger = onLog == null
        ? null
        : engineReceivePort(
            onPost: (kind) {
              if (kind != _Event.wake || started == nullptr) return;
              _drain(
                server: started,
                worker: 0,
                handle: (kind, _, bytes) {
                  if (kind == _Event.log) onLog(readLog(bytes));
                },
                onError: onError,
              );
            },
            name: 'engine logger',
          );
    final error = calloc<Pointer<Uint8>>();
    final errorLength = calloc<IntPtr>();
    final native = calloc<Uint8>(config.length);
    try {
      native.asTypedList(config.length).setAll(0, config);
      final server = engineServerStart(
        native,
        config.length,
        logger == null ? 0 : enginePort(logger),
        error,
        errorLength,
      );
      started = server;
      if (server == nullptr) {
        logger?.close();
        final reason = utf8.decode(error.value.asTypedList(errorLength.value));
        engineFree(error.value, errorLength.value);
        throw EngineStartError(reason);
      }
      return EngineServer._(
        server: server,
        logger: logger,
        port: engineServerPort(server),
        worker: EngineWorker._attached(address: server.address, onRequest: onRequest, onError: onError),
      );
    } finally {
      calloc
        ..free(native)
        ..free(error)
        ..free(errorLength);
    }
  }

  /// The address of the server, which another isolate hands to
  /// [EngineWorker.attach] to serve requests too.
  ///
  /// Throws a [StateError] once [shutdown] finished: a worker attached to
  /// a freed server would be the first to touch freed memory.
  int get address {
    if (_isFreed) throw StateError('the server is shut down');
    return _server.address;
  }

  /// What the engine counted so far, in the text format of Prometheus, to
  /// append to what the metrics route of the project serves.
  ///
  /// Throws a [StateError] once [shutdown] finished, since the server may
  /// be freed by then.
  String metrics() {
    if (_isFreed) throw StateError('the server is shut down');
    final length = calloc<IntPtr>();
    try {
      final data = engineServerMetrics(_server, length);
      final text = utf8.decode(data.asTypedList(length.value));
      engineFree(data, length.value);
      return text;
    } finally {
      calloc.free(length);
    }
  }

  /// Stops the server: it stops accepting, closes every socket with its
  /// going-away code, lets the requests in flight finish within [grace],
  /// then drops what is left and gives back the reference of this isolate.
  ///
  /// An [EngineWorker] another isolate attached keeps the server alive
  /// until it closes, before or after this, so the isolates stop in any
  /// order. A second call returns the stop the first one started, whatever
  /// its [grace], since the reference of this isolate can be given back
  /// only once.
  Future<void> shutdown({Duration grace = const Duration(seconds: 8)}) => _stopped ??= _stop(grace);

  /// Stops the server within [grace] and gives back the reference of this
  /// isolate, once.
  Future<void> _stop(Duration grace) async {
    final stopped = Completer<void>();
    final done = engineReceivePort(
      onPost: (_) {
        if (!stopped.isCompleted) stopped.complete();
      },
      name: 'engine shutdown',
    );
    engineServerShutdown(_server, grace.inMilliseconds, enginePort(done));
    await stopped.future;
    done.close();
    _worker.close();
    engineWorkerDetach(_server, 0);
    _logger?.close();
    _isFreed = true;
    engineServerFree(_server);
  }
}
