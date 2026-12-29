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

part of '../wire.dart';

/// What a request asks, as the engine read and routed it.
///
/// Every text is as the client sent it: the path and the parameters are
/// still percent-encoded, so a route decodes only what it reads and `%2F`
/// stays apart from `/`. A header value is read byte for byte as Latin-1,
/// as `dart:io` reads it, since HTTP does not say a header is UTF-8.
///
/// ```dart
/// // GET /todos/42?done=true on the route /todos/<id>
/// head.params['id']; // 42
/// head.header('accept'); // application/json
/// ```
final class RequestHead {
  /// The number of the route in the order the routes were given, or
  /// `0xFFFFFFFF` for a request no route matched, handed over because the
  /// fallback is on.
  final int route;

  /// The method, in capitals; a `HEAD` served by a `GET` route says
  /// `HEAD`.
  final String method;

  /// Whether the request arrived over HTTPS, ended by the engine or by a
  /// proxy that says so.
  final bool isHttps;

  /// The HTTP version: `HTTP/1.0`, `HTTP/1.1` or `HTTP/2`.
  final String version;

  /// Whether the request opens a WebSocket that the route may accept.
  ///
  /// On a route given `EngineSocketOptions`, the engine checked the whole
  /// opening, its `Origin` included, and answered a plain request itself.
  /// On any other route, and on the fallback, an opening that passes every
  /// check but the origin arrives with this set: the code that accepts it
  /// checks the `Origin` first, and code that does not answers it as any
  /// other request.
  final bool isWebSocketOpened;

  /// Whether the body arrives from the connection, to read by chunks,
  /// rather than with the request or not at all.
  final bool isBodyStreamed;

  /// The path, percent-encoded, without its query.
  final String path;

  /// The query, without its `?`, or null when the address has none.
  final String? query;

  /// The host the request was sent to, or null for HTTP/1.0 without one.
  final String? host;

  /// The address of the client, the connection's or the one trusted
  /// proxies wrote.
  final String clientIp;

  /// The address of the other end of the connection, without its port:
  /// `127.0.0.1`, `::1`, or `fe80::1%3` for a link-local address with its
  /// zone, ready for `InternetAddress.tryParse`.
  final String peerIp;

  /// The port of the other end of the connection.
  final int peerPort;

  /// The identifier of the request, sent back in `x-request-id`.
  final String requestId;

  /// The trace the request runs in: the one the trusted proxies passed on
  /// in `traceparent` and `tracestate` when it is valid, a new one
  /// otherwise; null only when the engine could not draw an identifier,
  /// and the code that serves the request starts its own.
  ///
  /// Without trusted proxies the engine never continues the trace a
  /// client wrote, which it could forge.
  final TraceSpan? trace;

  /// The pattern of the route, `/todos/<id>`, or null for the fallback.
  final String? pattern;

  /// The parameters of the route by name, percent-encoded.
  final Map<String, String> params;

  /// Every header as the client sent it, names lowercase, a repeated one
  /// once per value, in order.
  final List<HeaderField> headers;

  /// The subprotocols a WebSocket opening offers, in its order.
  final List<String> protocols;

  /// The head of a request, as [readRequest] decodes it.
  const RequestHead({
    required this.route,
    required this.method,
    required this.isHttps,
    required this.version,
    required this.isWebSocketOpened,
    required this.isBodyStreamed,
    required this.path,
    required this.query,
    required this.host,
    required this.clientIp,
    required this.peerIp,
    required this.peerPort,
    required this.requestId,
    required this.trace,
    required this.pattern,
    required this.params,
    required this.headers,
    required this.protocols,
  });

  /// The first value of the header [name], lowercase, or null.
  String? header(String name) {
    for (final field in headers) {
      if (field.name == name) return field.value;
    }
    return null;
  }
}

/// A request head and the body that came with it, as [readRequest] reads
/// them from the bytes of the engine.
///
/// ```dart
/// final decoded = readRequest(bytes);
/// decoded.head.path; // /todos
/// decoded.body?.length; // 12, or null when the body streams
/// ```
final class DecodedRequest {
  /// The head of the request.
  final RequestHead head;

  /// The whole body when it came with the head, or null when it streams or
  /// there is none.
  final Uint8List? body;

  /// The [head] of a request and its [body].
  const DecodedRequest({required this.head, required this.body});
}

/// The request in [bytes], in the layout of `wire::request`.
///
/// Throws a [FormatException] for bytes that are cut short, hold more than
/// the layout, or a text that is not UTF-8.
DecodedRequest readRequest(Uint8List bytes) => _Reader(bytes).request();
