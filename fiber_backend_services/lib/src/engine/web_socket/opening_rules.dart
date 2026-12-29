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

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';

/// The operations of `engine_services` this file calls.
abstract final class _Op {
  /// `WEB_SOCKET_OPENING`.
  static const int opening = 0x1090;

  /// `WEB_SOCKET_ORIGIN`.
  static const int origin = 0x1091;

  /// `WEB_SOCKET_PROTOCOL`.
  static const int protocol = 0x1092;
}

/// What the headers of a request make of it as a WebSocket opening, by the
/// engine's checks.
enum WebSocketOpening {
  /// Not an opening, a plain request: `Upgrade` does not name `websocket`.
  /// A route answers it 404.
  plain,

  /// An opening that misses or mistakes what RFC 6455 asks: a method other
  /// than `GET`, a version other than HTTP/1.1, a `Connection` without
  /// `upgrade`, a `Sec-WebSocket-Version` other than 13, or a key that is
  /// not 16 bytes in base64. A route answers it 400.
  invalid,

  /// An opening the engine accepts, its origin left to the host.
  valid,
}

/// The engine's verdict on a request of [method] over [version], such as
/// `HTTP/1.1`, with [headers], as an opening of a WebSocket, its origin
/// aside.
///
/// The engine checks every opening of a WebSocket route itself; a host
/// that upgrades a request on another route reads the same verdict here,
/// so a socket opens on the same requests whichever way it is declared.
///
/// ```dart
/// checkWebSocketHandshake(method: 'GET', version: 'HTTP/1.1', headers: {'upgrade': 'websocket'});
/// // WebSocketOpening.invalid: no Connection, version or key
/// ```
WebSocketOpening checkWebSocketHandshake({
  required String method,
  required String version,
  required Map<String, String> headers,
}) {
  final answer = kitCall(
    op: _Op.opening,
    write: (arguments) {
      arguments
        ..text(method)
        ..text(version)
        ..u32(headers.length);
      for (final MapEntry(:key, :value) in headers.entries) {
        arguments
          ..text(key)
          ..text(value);
      }
    },
  );
  return WebSocketOpening.values[answer.u8()];
}

/// Whether a page of [origin], the `Origin` a browser sent, may open a
/// socket under [allowed], by the rule the engine checks a WebSocket route
/// with: the origin the request was sent to, [scheme] and [host] as the
/// host read them, when [allowed] is null, any page when it holds `*`, and
/// its origins alone, without case, otherwise.
///
/// ```dart
/// webSocketOriginAdmitted(origin: 'https://app.test', scheme: 'https', host: 'app.test'); // true
/// webSocketOriginAdmitted(origin: 'https://evil.test', scheme: 'https', host: 'app.test'); // false
/// ```
bool webSocketOriginAdmitted({
  required String origin,
  required String scheme,
  required String host,
  List<String>? allowed,
}) => kitCall(
  op: _Op.origin,
  write: (arguments) {
    arguments
      ..text(origin)
      ..text(scheme)
      ..text(host)
      ..u8(allowed == null ? 0 : 1);
    if (allowed != null) arguments.texts(allowed);
  },
).boolean();

/// The subprotocol a socket opens with: the first of [preferred], the
/// server's in its order, that [requested], the `Sec-WebSocket-Protocol`
/// of the client, offers, or null.
///
/// ```dart
/// webSocketProtocol(requested: 'bearer.abc, scribe', preferred: ['scribe']); // scribe
/// ```
String? webSocketProtocol({required String? requested, required List<String> preferred}) => kitCall(
  op: _Op.protocol,
  write: (arguments) => arguments
    ..texts([?requested])
    ..texts(preferred),
).optionalText();
