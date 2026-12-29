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

/// The certificate and key a server speaks HTTPS with.
final class EngineTls {
  /// The path of the certificate chain, PEM.
  final String certificatePath;

  /// The path of the private key, PEM.
  final String keyPath;

  /// The certificate chain at [certificatePath] and the private key at
  /// [keyPath], both PEM.
  const EngineTls({required this.certificatePath, required this.keyPath});

  /// These files in the JSON the engine reads.
  Map<String, Object?> toJson() => {
    'certificatePath': certificatePath,
    'keyPath': keyPath,
  };
}

/// What the deployment decides about a server: where it listens and the
/// bounds that hold for every route.
///
/// Every field left null keeps the default of the engine, which each
/// field names. The engine checks the whole at the start and refuses a
/// server it cannot serve safely, a `*` among [corsOrigins] or a
/// [maxConcurrentRequests] of 0, with an [EngineStartError].
///
/// ```dart
/// const settings = EngineSettings(
///   port: 8080,
///   corsOrigins: ['https://app.example.com'],
///   requestDeadline: Duration(seconds: 10),
/// );
/// ```
final class EngineSettings {
  /// The address to listen on, `0.0.0.0` by default; `::` listens on IPv6
  /// too where the system is dual-stack.
  final String? address;

  /// The port to listen on, 8080 by default; 0 lets the system pick one,
  /// which [EngineServer.port] then gives.
  final int? port;

  /// Whether other processes may listen on the same port at once, through
  /// `SO_REUSEPORT`, off by default; the system then spreads the
  /// connections between them.
  final bool? isPortReused;

  /// The certificate and key, for HTTPS; null for plain HTTP behind a
  /// proxy that ends TLS.
  final EngineTls? tls;

  /// The most requests in the hands of Dart at once, 1024 by default, from
  /// 1 to 65 536; one more is answered 503 without reaching Dart.
  final int? maxConcurrentRequests;

  /// The most connections open at once, 16 384 by default; one more is
  /// closed as soon as it is accepted.
  final int? maxConnections;

  /// How long a connection may stay idle, two minutes by default, which
  /// also bounds the arrival of the headers of a request.
  final Duration? idleTimeout;

  /// How long a new connection may take to finish TLS and send its first
  /// request, 10 seconds by default, never more than [idleTimeout]: a
  /// client that sends its hello a byte at a time holds a connection this
  /// long and no longer.
  final Duration? handshakeTimeout;

  /// How long Dart may take to answer a route that gives no deadline of
  /// its own, 30 seconds by default.
  final Duration? requestDeadline;

  /// The most headers a request may carry, 100 by default, from 1 to 1000.
  final int? maxHeaders;

  /// The most bytes the request line and headers may take, 64 KiB by
  /// default, from 8 KiB to 1 MiB.
  final int? maxHeadBytes;

  /// The most streams one HTTP/2 connection may have open at once, 256 by
  /// default, from 1 to 1000.
  final int? maxConcurrentStreams;

  /// The origins whose pages may call the routes with the cookies of their
  /// user, such as `https://app.example.com`; empty, the default, turns
  /// CORS off.
  final List<String>? corsOrigins;

  /// How many proxies in front of the server write `X-Forwarded-For` and
  /// may be believed, 0 by default.
  final int? trustedProxyHops;

  /// The `X-Powered-By` of every answer, none by default: it tells a
  /// scanner which flaws to try and a client nothing it needs.
  final String? poweredBy;

  /// Whether a request no route matches reaches Dart rather than being
  /// answered 404 by the engine, off by default.
  final bool? isFallback;

  /// The largest body a request no route matches may carry when it reaches
  /// Dart, 16 MiB by default, as a route: a project that reads larger
  /// bodies in its own routing, below the fallback, raises it.
  final int? fallbackMaxBodyBytes;

  /// How long the body of a request no route matches may take to arrive
  /// when it reaches Dart, 30 seconds by default, as a route.
  final Duration? fallbackBodyTimeout;

  /// The close code every socket receives when the server shuts down,
  /// 4503 by default, which tells a client to reconnect elsewhere.
  final int? goingAwayCode;

  /// Whether each request is logged as a line of the logger
  /// `http:access`, on by default.
  final bool? isAccessLogged;

  /// The first word of every metric, `engine` by default:
  /// `engine_http_requests_total`.
  final String? metricsPrefix;

  /// The settings of a server, each null for the default of the engine.
  const EngineSettings({
    this.address,
    this.port,
    this.isPortReused,
    this.tls,
    this.maxConcurrentRequests,
    this.maxConnections,
    this.idleTimeout,
    this.handshakeTimeout,
    this.requestDeadline,
    this.maxHeaders,
    this.maxHeadBytes,
    this.maxConcurrentStreams,
    this.corsOrigins,
    this.trustedProxyHops,
    this.poweredBy,
    this.isFallback,
    this.fallbackMaxBodyBytes,
    this.fallbackBodyTimeout,
    this.goingAwayCode,
    this.isAccessLogged,
    this.metricsPrefix,
  });

  /// These settings in the JSON the engine reads, without the fields left
  /// to its defaults.
  Map<String, Object?> toJson() => {
    'address': ?address,
    'port': ?port,
    'reusePort': ?isPortReused,
    'tls': ?tls?.toJson(),
    'maxConcurrentRequests': ?maxConcurrentRequests,
    'maxConnections': ?maxConnections,
    'idleTimeoutMs': ?idleTimeout?.inMilliseconds,
    'handshakeTimeoutMs': ?handshakeTimeout?.inMilliseconds,
    'requestDeadlineMs': ?requestDeadline?.inMilliseconds,
    'maxHeaders': ?maxHeaders,
    'maxHeadBytes': ?maxHeadBytes,
    'maxConcurrentStreams': ?maxConcurrentStreams,
    'corsOrigins': ?corsOrigins,
    'trustedProxyHops': ?trustedProxyHops,
    'poweredBy': ?poweredBy,
    'fallback': ?isFallback,
    'fallbackMaxBodyBytes': ?fallbackMaxBodyBytes,
    'fallbackBodyTimeoutMs': ?fallbackBodyTimeout?.inMilliseconds,
    'goingAwayCode': ?goingAwayCode,
    'accessLog': ?isAccessLogged,
    'metricsPrefix': ?metricsPrefix,
  };
}
