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
import 'dart:io';
import 'dart:typed_data';

/// A local relay to a real Postgres, which a test puts in front of it to
/// play a host the server of the tests cannot be.
///
/// The tests reach one Postgres, a primary that takes writes. A relay that
/// asks the server for read-only sessions plays a standby that refuses
/// writes, so that the failover of a pool to its next host runs against a
/// real server rather than a fake of its protocol. A relay that listens on
/// a Unix socket plays the socket the Cloud SQL connector opens, which the
/// server of the tests, in its container, does not share. A relay that
/// answers the request for TLS itself, with a certificate a test made,
/// plays a managed database signed by an authority of its own, which the
/// server of the tests, without TLS, cannot.
///
/// Each connection the relay accepts opens one to the upstream server and
/// copies the bytes both ways, after rewriting the first message, the
/// startup message of the client, when the relay changes the session. It
/// counts the exchanges the server ends, so that a test can tell how many
/// round trips a query costs.
///
/// ```dart
/// final relay = await PostgresRelay.start('127.0.0.1', 5432, readOnly: true);
/// // postgres://app:secret@127.0.0.1:${relay.port}/main?sslmode=disable
/// await relay.close();
/// ```
final class PostgresRelay {
  /// The protocol version a startup message carries, 3.0.
  static const int _protocolVersion = 196608;

  /// The socket the relay accepts connections on.
  final ServerSocket _server;

  /// The host of the upstream Postgres.
  final String _upstreamHost;

  /// The port of the upstream Postgres.
  final int _upstreamPort;

  /// Whether each relayed session refuses writes.
  final bool _isReadOnly;

  /// The certificate and key the relay ends the TLS of each client with,
  /// or null when it relays the bytes as they come.
  final SecurityContext? _tls;

  /// How long after it arrives a piece a client sends reaches the server.
  final Duration _delay;

  /// The connections open through the relay, closed with it.
  final Set<Socket> _open = {};

  /// The subscriptions that read the `SSLRequest` of each client, paused
  /// while the handshake holds the socket and cancelled with the relay.
  final List<StreamSubscription<Uint8List>> _requestReads = [];

  /// The count [accepted] reads.
  int _accepted = 0;

  /// The count [exchanges] reads.
  int _exchanges = 0;

  /// The count [secured] reads.
  int _secured = 0;

  /// A relay that listens on [_server].
  PostgresRelay._({
    required this._server,
    required this._upstreamHost,
    required this._upstreamPort,
    this._isReadOnly = false,
    this._tls,
    this._delay = Duration.zero,
  }) {
    _server.listen(_relay);
  }

  /// Starts a relay to the Postgres at [host] and [port], listening on a
  /// free port of the loopback address.
  ///
  /// With [isReadOnly], each session it relays refuses writes, as the
  /// session of a standby does, by the `options` of its startup message,
  /// `-c default_transaction_read_only=on`. With [delay], each piece a
  /// client sends reaches the server [delay] after it arrived, in order,
  /// as across a network where a round trip takes that long: a client
  /// that waits for each answer before it sends the next statement pays
  /// [delay] per statement, one that sends them together pays it once.
  static Future<PostgresRelay> start({
    required String host,
    required int port,
    bool isReadOnly = false,
    Duration delay = Duration.zero,
  }) async => PostgresRelay._(
    server: await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
    upstreamHost: host,
    upstreamPort: port,
    isReadOnly: isReadOnly,
    delay: delay,
  );

  /// Starts a relay to the Postgres at [host] and [port], listening on the
  /// Unix socket `.s.PGSQL.5432` in [directory], where libpq looks for the
  /// socket of a server on the default port.
  static Future<PostgresRelay> onSocket({required String directory, required String host, required int port}) async =>
      PostgresRelay._(
        server: await ServerSocket.bind(
          InternetAddress(
            '$directory/.s.PGSQL.5432',
            type: InternetAddressType.unix,
          ),
          0,
        ),
        upstreamHost: host,
        upstreamPort: port,
      );

  /// Starts a relay to the Postgres at [host] and [port], listening on a
  /// free port of the loopback address, that answers the request for TLS
  /// of each client and ends its TLS with the certificate of [tls], then
  /// relays the session in clear to the upstream server.
  static Future<PostgresRelay> withTls({required String host, required int port, required SecurityContext tls}) async =>
      PostgresRelay._(
        server: await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
        upstreamHost: host,
        upstreamPort: port,
        tls: tls,
      );

  /// How many connections the relay has accepted.
  int get accepted => _accepted;

  /// The port the relay listens on.
  int get port => _server.port;

  /// Stops listening and closes every relayed connection.
  Future<void> dispose() async {
    await _server.close();
    for (final socket in _open) {
      socket.destroy();
    }
    await Future.wait(_requestReads.map((read) => read.cancel()).toList());
  }

  /// How many exchanges the upstream server ended, each `ReadyForQuery`
  /// it sent: one per round trip of a client that waits for the answer
  /// of a statement before it sends the next.
  int get exchanges => _exchanges;

  /// How many connections finished their TLS handshake with the relay.
  int get secured => _secured;

  /// Relays [accepted] to a connection of its own to the upstream server,
  /// once its TLS is ended when the relay has a certificate.
  ///
  /// A client whose handshake fails is closed and never reaches upstream.
  Future<void> _relay(Socket accepted) async {
    _accepted++;
    _open.add(accepted);
    final Socket client;
    try {
      client = await _secure(accepted);
    } on Object {
      accepted.destroy();
      return;
    }
    final upstream = await Socket.connect(_upstreamHost, _upstreamPort);
    _open.addAll([client, upstream]);
    final first = BytesBuilder(copy: false);
    var isStarted = false;
    var sent = Future<void>.value();
    client.listen(
      (bytes) {
        if (isStarted && _delay > Duration.zero) {
          final due = DateTime.now().add(_delay);
          sent = sent.then((_) async {
            final wait = due.difference(DateTime.now());
            if (wait > Duration.zero) await Future<void>.delayed(wait);
            upstream.add(bytes);
          });
          return;
        }
        if (isStarted) return upstream.add(bytes);
        first.add(bytes);
        final buffered = first.toBytes();
        if (buffered.length < 4) return;
        final length = ByteData.sublistView(buffered).getUint32(0);
        if (buffered.length < length) return;
        isStarted = true;
        upstream
          ..add(_startup(buffered.sublist(0, length)))
          ..add(buffered.sublist(length));
      },
      onDone: upstream.destroy,
      onError: (Object _) => upstream.destroy(),
    );
    final frames = _ServerFrames(() => _exchanges++);
    upstream.listen(
      (bytes) {
        frames.add(bytes);
        client.add(bytes);
      },
      onDone: client.destroy,
      onError: (Object _) => client.destroy(),
    );
  }

  /// [client] once its TLS is ended: the relay reads its request for TLS,
  /// the eight bytes of an `SSLRequest`, answers `S`, and runs the
  /// handshake as the server; [client] as it is without a certificate.
  ///
  /// The subscription that read the request is paused until the relay
  /// closes, which cancels it: the handshake takes the socket over from it.
  Future<Socket> _secure(Socket client) async {
    final tls = _tls;
    if (tls == null) return client;
    final request = Completer<void>();
    var received = 0;
    final read = client.listen((bytes) {
      received += bytes.length;
      if (received >= 8 && !request.isCompleted) request.complete();
    });
    _requestReads.add(read);
    await request.future;
    read.pause();
    client.add(const [0x53]);
    final secure = await SecureSocket.secureServer(client, tls);
    _secured++;
    _open.add(secure);
    return secure;
  }

  /// The first message of a client, [message], with the `options` that
  /// make its session read-only when this relay plays a standby.
  ///
  /// A message that is not a startup message, such as a request for TLS,
  /// is sent as it is.
  Uint8List _startup(Uint8List message) {
    final view = ByteData.sublistView(message);
    if (!_isReadOnly || view.getUint32(4) != _protocolVersion) return message;
    final options = 'options\x00-c default_transaction_read_only=on\x00'.codeUnits;
    final rewritten = BytesBuilder()
      ..add(Uint8List(4))
      ..add(message.sublist(4, message.length - 1))
      ..add(options)
      ..addByte(0);
    final bytes = rewritten.toBytes();
    ByteData.sublistView(bytes).setUint32(0, bytes.length);
    return bytes;
  }
}

/// The messages of a Postgres server read from the bytes it sends, which
/// calls [_onReady] at each `ReadyForQuery`.
///
/// Each message is a type byte, then its length on four bytes, counting
/// itself; a chunk of bytes may hold several messages, or part of one.
final class _ServerFrames {
  /// Called at each `ReadyForQuery`, type `Z`.
  final void Function() _onReady;

  /// The bytes of a message not received whole yet.
  final BytesBuilder _pending = BytesBuilder(copy: false);

  /// Frames that call [_onReady] at each `ReadyForQuery`.
  _ServerFrames(this._onReady);

  /// Reads the messages [bytes] completes.
  void add(List<int> bytes) {
    _pending.add(bytes);
    final buffered = _pending.takeBytes();
    var offset = 0;
    while (buffered.length - offset >= 5) {
      final length = ByteData.sublistView(buffered, offset + 1).getUint32(0);
      if (buffered.length - offset < length + 1) break;
      if (buffered[offset] == 0x5a) _onReady();
      offset += length + 1;
    }
    _pending.add(Uint8List.sublistView(buffered, offset));
  }
}
