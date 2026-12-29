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

/// The bounds of the sockets of a WebSocket route.
///
/// Each default closes a way a socket can hold the server: a page of
/// another site opening one with the cookies of its visitor, a client gone
/// without closing, a message of a gigabyte.
final class EngineSocketOptions {
  /// The origins whose pages may open a socket; null lets in the pages of
  /// the origin the request was sent to and no other, and `*` any page.
  final List<String>? allowedOrigins;

  /// The subprotocols the route speaks, in order of preference.
  final List<String> protocols;

  /// How often the server pings, 15 seconds by default.
  final Duration? pingInterval;

  /// The largest message accepted, 64 KiB by default.
  final int? maxMessageBytes;

  /// The bounds of a socket, each null for the engine's default.
  const EngineSocketOptions({
    this.allowedOrigins,
    this.protocols = const [],
    this.pingInterval,
    this.maxMessageBytes,
  });
}

/// What answers a route the engine serves itself.
enum EngineAnswer {
  /// The probes below `/_health`: `live` and `ready` to a `GET` or `HEAD`,
  /// 405 to another method, 404 to another path.
  health,

  /// The scrape of `/_metrics`, answered to the bearer of the token given
  /// to `EngineServer.start` and 404 to everyone else.
  metrics,
}

/// One route of a server: its methods, its pattern and its bounds.
///
/// A pattern names its parameters, `<name>` for one segment and
/// `<name|expression>` for what the expression takes, and the values reach
/// [RequestHead.params] still percent-encoded. A route without a parameter
/// answers before one with parameters, and among those the first given
/// wins.
///
/// ```dart
/// const todo = EngineRoute(methods: ['GET', 'DELETE'], pattern: '/todos/<id>');
/// const feed = EngineRoute(methods: [], pattern: '/feed', socket: EngineSocketOptions());
/// ```
final class EngineRoute {
  /// The methods, in capitals; empty answers every one.
  final List<String> methods;

  /// The path, `/todos/<id>`.
  final String pattern;

  /// The bounds of the sockets, for a route that opens WebSockets.
  final EngineSocketOptions? socket;

  /// The largest body, 16 MiB by default.
  final int? maxBodyBytes;

  /// The time the whole body may take to arrive, 30 seconds by default.
  final Duration? bodyTimeout;

  /// The largest body read before the request reaches Dart, which then
  /// comes with it, 64 KiB by default.
  final int? inlineBodyBytes;

  /// How long Dart may take to answer, the server's deadline by default.
  final Duration? deadline;

  /// Whether the answers carry the headers that keep a browser from
  /// reading them as a page.
  final bool isSecurityHeaders;

  /// Whether the trusted origins of CORS apply.
  final bool isCors;

  /// What answers the route in the process, without a worker, null for a
  /// route of Dart: the health probes or the metrics scrape.
  ///
  /// The engine answers such a route on its own threads, so a probe never
  /// waits behind the requests of the routes. The handler the dispatch
  /// holds for it is never called.
  final EngineAnswer? answer;

  /// A route answering [methods] on [pattern], opening WebSockets when
  /// [socket] is given; every bound left null keeps the engine's default.
  const EngineRoute({
    required this.methods,
    required this.pattern,
    this.socket,
    this.maxBodyBytes,
    this.bodyTimeout,
    this.inlineBodyBytes,
    this.deadline,
    this.isSecurityHeaders = true,
    this.isCors = true,
    this.answer,
  });

  /// This route in the JSON the engine reads.
  Map<String, Object?> toJson() => {
    'methods': methods,
    'pattern': pattern,
    if (socket case final socket?)
      'websocket': {
        'allowedOrigins': ?socket.allowedOrigins,
        'protocols': socket.protocols,
        'pingIntervalMs': ?socket.pingInterval?.inMilliseconds,
        'maxMessageBytes': ?socket.maxMessageBytes,
      },
    'maxBodyBytes': ?maxBodyBytes,
    'bodyTimeoutMs': ?bodyTimeout?.inMilliseconds,
    'inlineBodyBytes': ?inlineBodyBytes,
    'deadlineMs': ?deadline?.inMilliseconds,
    'securityHeaders': isSecurityHeaders,
    'cors': isCors,
    'answer': ?answer?.name,
  };
}
