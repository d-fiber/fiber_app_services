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

import 'dart:async';
import 'dart:convert';

import 'package:fiber_backend_services/src/engine/engine.dart'
    show WebSocketOpening, checkWebSocketHandshake, webSocketOriginAdmitted, webSocketProtocol;
import 'package:fiber_backend_services/src/http/routing/pipeline.dart';
import 'package:fiber_backend_services/src/http/runtime.dart';
import 'package:fiber_backend_services/src/http/web_socket/route_socket.dart';
import 'package:meta/meta.dart';

/// A handler that upgrades a request to a WebSocket and hands the
/// [RouteSocket] to [onConnection].
///
/// [RouteSocket.protocol] is the subprotocol agreed with the client, the
/// first of [protocols], in their order, that the client offers, or null
/// when it offers none of them. Without [protocols], the handler
/// agrees on `scribe` when the client offers it: a browser that carries
/// its token as the subprotocol `bearer.<token>` offers `scribe` beside
/// it, and refuses an upgrade whose answer names none of the subprotocols
/// it asked for. The token itself is never sent back, since a header of
/// the answer may be written to the log of a proxy.
///
/// The defaults are those of a `Subscription`, so that a raw socket is no
/// weaker than one: a browser cookie rides along with every upgrade, so a
/// page of any site could otherwise open a socket in the name of the user
/// it runs for; a client could otherwise make the server hold a message of
/// any size; and a client that vanishes without closing would otherwise
/// hold its socket until the system notices, which can take hours.
///
/// With [allowedOrigins] null, only the pages of the origin the request
/// was sent to may open a socket; a list lets in its
/// origins alone, compared without case, and `*` in it any origin, the
/// rule the engine checks a `Subscription` with. A browser whose `Origin`
/// is refused gets 403, and a request without an `Origin`, from a client
/// outside a browser, is let in either way. The
/// server pings the client every [pingInterval], 15 seconds by default,
/// and closes a connection that stops answering. A client message that
/// grows past [maxMessageBytes], 64 KiB by default, closes the connection
/// with code 1009, "message too big", before the server gathers it. A
/// request that is not a WebSocket upgrade answers 404, and one that misses
/// or mistakes what RFC 6455 asks, its method, `Connection`,
/// `Sec-WebSocket-Version` 13, HTTP/1.1 or `Sec-WebSocket-Key`, answers
/// 400, as the engine answers on a `Subscription`. No compression is
/// negotiated, so a frame is the size it declares.
///
/// The verdict on the headers, the origin rule and the choice of the
/// subprotocol are the engine's own ([checkWebSocketHandshake],
/// [webSocketOriginAdmitted], [webSocketProtocol]), then the opening is
/// accepted with these bounds, and the engine carries the socket. A
/// request no engine received, one built in memory, has no connection to
/// upgrade and answers 400.
///
/// ```dart
/// final handler = webSocketHandler(
///   (socket) => socket.messages.listen(socket.send),
///   allowedOrigins: ['https://app.example.com'],
///   maxMessageBytes: 16 * 1024,
/// );
/// ```
Handler webSocketHandler(
  void Function(RouteSocket socket) onConnection, {
  Iterable<String>? protocols,
  Iterable<String>? allowedOrigins,
  Duration pingInterval = const Duration(seconds: 15),
  int maxMessageBytes = 64 * 1024,
}) => _upgrader(
  onConnection: (socket) => onConnection(_track(socket)),
  allowedOrigins: allowedOrigins?.toList(),
  protocols: protocols ?? const {subscriptionProtocol},
  pingInterval: pingInterval,
  maxMessageBytes: maxMessageBytes,
);

/// The handler of a `Subscription`: [webSocketHandler] with a socket that
/// refuses to hold more than [maxBufferedBytes] for its client, for the
/// session that [onConnection] starts.
///
/// [allowedOrigins] follows the rule of [webSocketHandler]: null for the
/// origin the request was sent to alone, a list for its origins, `*` in it
/// for any.
///
/// ```dart
/// final upgrade = subscriptionUpgrade(
///   (socket) => session.start(socket),
///   allowedOrigins: null,
///   pingInterval: const Duration(seconds: 15),
///   maxMessageBytes: 64 * 1024,
///   maxBufferedBytes: 1 << 20,
/// );
/// ```
@internal
Handler subscriptionUpgrade(
  void Function(RouteSocket socket) onConnection, {
  required List<String>? allowedOrigins,
  required Duration pingInterval,
  required int maxMessageBytes,
  required int maxBufferedBytes,
}) => _upgrader(
  onConnection: onConnection,
  allowedOrigins: allowedOrigins,
  protocols: const {subscriptionProtocol},
  pingInterval: pingInterval,
  maxMessageBytes: maxMessageBytes,
  maxBufferedBytes: maxBufferedBytes,
);

/// The subprotocol a socket of a `Subscription` agrees on, `scribe`, the only
/// one its upgrade answers, and the one [webSocketHandler] agrees on when
/// it is given no other.
///
/// A client that carries its token as the subprotocol `bearer.<token>`
/// offers `scribe` beside it, and the server picks `scribe`, so the token is
/// never sent back; a client that offers none opens all the same.
@internal
const subscriptionProtocol = 'scribe';

/// Whether the `Origin` of a browser may open a socket of [request] under
/// [allowedOrigins]: the origin the request was sent to when it is null,
/// any page when it holds `*`, its origins alone, without case, otherwise.
///
/// The scheme and the host are those the engine read, `X-Forwarded-Proto`
/// and `X-Forwarded-Host` counting only behind `TRUSTED_PROXY_HOPS`, so a
/// server behind a proxy that ends TLS compares the origin the browser
/// saw.
bool _admits({
  required Request request,
  required String origin,
  required List<String>? allowedOrigins,
}) {
  final uri = request.uri;
  return webSocketOriginAdmitted(
    origin: origin,
    scheme: uri.scheme,
    host: uri.hasPort ? '${uri.host}:${uri.port}' : uri.host,
    allowed: allowedOrigins,
  );
}

/// The handler that upgrades a request to a WebSocket and hands its
/// [RouteSocket] to [onConnection], bounding its messages to
/// [maxMessageBytes], pinging every [pingInterval] and, when given,
/// holding at most [maxBufferedBytes] for its client; [allowedOrigins]
/// says which pages may open it, as [webSocketHandler] describes.
///
/// It holds the handshake both [webSocketHandler] and
/// [subscriptionUpgrade] answer with, which [webSocketHandler] describes.
/// Once the socket is open, it throws a [WebSocketAccepted], so that
/// the middleware above knows the request answered itself.
Handler _upgrader({
  required void Function(RouteSocket socket) onConnection,
  required List<String>? allowedOrigins,
  required Iterable<String> protocols,
  required Duration pingInterval,
  required int maxMessageBytes,
  int? maxBufferedBytes,
}) {
  final preferred = protocols.toList();
  return (context) {
    final request = context.request;
    final headers = request.headers;
    final exchange = engineRequestOf(request);
    switch (checkWebSocketHandshake(
      method: request.method.value,
      version: exchange?.head.version ?? 'HTTP/1.1',
      headers: headers,
    )) {
      case WebSocketOpening.plain:
        return _notFound();
      case WebSocketOpening.invalid:
        return _badRequest('a header misses or is not what RFC 6455 asks.');
      case WebSocketOpening.valid:
        break;
    }
    if (exchange == null) return _badRequest('no connection to upgrade.');
    final origin = headers['origin'];
    if (origin != null && !_admits(request: request, origin: origin, allowedOrigins: allowedOrigins)) {
      return _response(
        status: 403,
        title: '403 Forbidden',
        message: 'WebSocket upgrade refused: invalid origin "$origin".',
      );
    }
    if (!exchange.head.isWebSocketOpened) return _badRequest('a header misses or is not what RFC 6455 asks.');
    final protocol = webSocketProtocol(
      requested: headers['sec-websocket-protocol'],
      preferred: preferred,
    );
    final socket = exchange.acceptWebSocket(
      protocol: protocol,
      pingInterval: pingInterval,
      maxMessageBytes: maxMessageBytes,
      maxQueuedBytes: maxBufferedBytes,
    );
    if (socket == null) {
      return _response(
        status: 503,
        title: '503 Service Unavailable',
        message: 'The server is stopping.',
      );
    }
    onConnection(engineRouteSocket(socket: socket, protocol: protocol));
    throw const WebSocketAccepted();
  };
}

/// The sockets [webSocketHandler] opened in this isolate that are not
/// closed yet, which [closeWebSockets] closes when the server stops.
///
/// A socket enters when its upgrade is answered and leaves when it is
/// done, so the set holds only live connections; adding and removing cost
/// one hash each, against the handshake and the 101 every socket costs.
final _liveSockets = <RouteSocket>{};

/// Records [socket] in [_liveSockets] until it is done, whether it ends
/// cleanly or with an error, and returns it.
RouteSocket _track(RouteSocket socket) {
  _liveSockets.add(socket);
  socket.done.whenComplete(() => _liveSockets.remove(socket)).ignore();
  return socket;
}

/// Closes every socket [webSocketHandler] opened in this isolate and that
/// is still open, with [code] and [reason], and completes once each close
/// is done or failed.
///
/// `shutDownOnSignal` calls it when the server stops, with the code of
/// `Subscription.goingAwayCode`, so a socket a route opened itself tells
/// its client to connect again elsewhere, like a `Subscription` socket,
/// instead of being cut at exit with 1006. The engine gives a client that
/// does not answer the close frame five seconds before it drops the
/// connection, so a caller bounds the wait itself.
///
/// ```dart
/// await closeWebSockets(code: 4503, reason: 'going away');
/// ```
@internal
Future<void> closeWebSockets({required int code, required String reason}) async => Future.wait(
  [..._liveSockets]
      .map((socket) => socket.close(code: code, reason: reason).then<void>((_) {}, onError: (Object _) {}))
      .toList(),
);

/// The 404 of a request that is not a WebSocket upgrade.
Response _notFound() => _response(
  status: 404,
  title: '404 Not Found',
  message: 'Only WebSocket connections are supported.',
);

/// The 400 of an upgrade that misses something, saying [message].
Response _badRequest(String message) => _response(
  status: 400,
  title: '400 Bad Request',
  message: 'Invalid WebSocket upgrade request: $message',
);

/// A response of [status] whose HTML page shows [title] and [message],
/// both escaped.
Response _response({
  required int status,
  required String title,
  required String message,
}) {
  final page = htmlEscape.convert(title);
  return Response(
    statusCode: status,
    body:
        '<!doctype html><html><head><title>$page</title></head>'
        ' <body><h1>$page</h1><p>${htmlEscape.convert(message)}</p></body></html>',
    headers: {'content-type': 'text/html'},
  );
}
