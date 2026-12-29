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
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';
import 'package:fiber_backend_services/src/engine/kit/process/config/address_refusal.dart';
import 'package:meta/meta.dart';

/// The host and the port of one Valkey server, a Sentinel or a node of a
/// cluster.
///
/// ```dart
/// url.trusts(const ValkeyNode(host: 'node-2.cache.example.com', port: 6379)); // true
/// ```
@immutable
final class ValkeyNode {
  /// The host name or address of the server.
  final String host;

  /// The port of the server.
  final int port;

  /// The server at [host] on [port].
  const ValkeyNode({required this.host, required this.port});

  @override
  bool operator ==(Object other) => other is ValkeyNode && other.host == host && other.port == port;

  @override
  int get hashCode => Object.hash(host, port);

  @override
  String toString() => '$host:$port';
}

/// How the servers of a [ValkeyUrl] are reached.
enum ValkeyTopology {
  /// One server at the address, `valkey://`.
  server,

  /// The master a group of Sentinels names, found again after each
  /// failover, `valkey+sentinel://`.
  sentinel,

  /// The nodes of a cluster, each owning a share of the keys,
  /// `valkey+cluster://`.
  cluster,
}

/// The address of Valkey, read from `VALKEY_URL` by the client in Rust of
/// `fiber_scribe_core/services`, the one that connects to it.
///
/// ```text
/// valkey://:password@host:6379/0?pool=4&timeout_ms=2000
/// valkeys://user:password@host:6380
/// valkey+sentinel://:password@s1:26379,s2:26379,s3:26379/0?master=main
/// valkeys+cluster://user:password@node1:6379,node2:6379
/// ```
///
/// `valkeys` opens TLS; `redis` and `rediss` read the same as `valkey` and
/// `valkeys`. The parameters are `pool` (1 to 64, 4), `timeout_ms` (50 to
/// 60000, 2000), `connect_timeout_ms` (100 to 60000, 5000), `master`,
/// `sentinel_user`, `sentinel_password` and `prefix`, and the database is
/// the path, 0 to 15. A password over `valkey://` is accepted only towards
/// a host inside the network of the server: a loopback, private or
/// link-local address, or a name of a single label.
///
/// The address itself lives in Rust behind a handle, released once this
/// object is collected; the fields here are a copy, for the host to read.
///
/// ```dart
/// final url = ValkeyUrl.parse('valkey://:secret@127.0.0.1:56379/5?pool=2');
/// url.database; // 5
/// url.pool; // 2
/// final client = ValkeyClient(url);
/// ```
final class ValkeyUrl {
  /// The number of the address in Rust, which a client is made from.
  final int handle;

  /// How the servers of this address are reached.
  final ValkeyTopology topology;

  /// The hosts the address lists, in its order: the server, the Sentinels
  /// or the nodes of the cluster the client starts from. Never empty.
  final List<ValkeyNode> nodes;

  /// Whether every connection is encrypted with TLS.
  final bool isSecure;

  /// The database number, 0 to 15, selected on each connection.
  final int database;

  /// The user, for servers with access lists, or null.
  final String? username;

  /// The password, or null for a server without one.
  final String? password;

  /// The name of the master the Sentinels watch, or null for an address
  /// that is not [ValkeyTopology.sentinel].
  final String? master;

  /// The user the Sentinels ask for, or null.
  final String? sentinelUsername;

  /// The password the Sentinels ask for, or null when they ask for none.
  final String? sentinelPassword;

  /// How many connections the client of this address holds to each
  /// server, the `pool` of the address divided among the isolates that
  /// share it.
  final int pool;

  /// The longest a command waits for its reply.
  final Duration timeout;

  /// The longest a connection takes to open.
  final Duration connectTimeout;

  /// What every key and channel scribe writes on this address starts
  /// with, the `prefix` parameter, empty when absent; the client itself
  /// never reads it.
  final String prefix;

  /// Whether a connection to [host] would send the password in clear text
  /// to a host outside the network of the server, which the client then
  /// refuses to open.
  final bool isPasswordExposed;

  /// The address described by [answer], whose handle it holds.
  ValkeyUrl._(KitReader answer)
    : handle = answer.u64(),
      topology = ValkeyTopology.values[answer.u8()],
      nodes = List.unmodifiable([
        for (var count = answer.u32(); count > 0; count--) ValkeyNode(host: answer.text(), port: answer.u32()),
      ]),
      isSecure = answer.boolean(),
      database = answer.u32(),
      username = answer.optionalText(),
      password = answer.optionalText(),
      master = answer.optionalText(),
      sentinelUsername = answer.optionalText(),
      sentinelPassword = answer.optionalText(),
      pool = answer.u32(),
      timeout = Duration(milliseconds: answer.u32()),
      connectTimeout = Duration(milliseconds: answer.u32()),
      prefix = answer.text(),
      isPasswordExposed = answer.boolean() {
    answer.end();
    kitHandles.attach(this, handle);
  }

  /// The address in [raw], read for the variable [variable], trusting only
  /// [certificateAuthority], a PEM certificate, when given.
  ///
  /// [sharedBy] is the number of isolates that each open a client on this
  /// address: the `pool` is divided among them, rounded up and at least
  /// one each, so the process holds about `pool` connections whatever its
  /// number of isolates.
  ///
  /// Throws an [AddressRefusal] when the address is not usable, sends a
  /// password in clear text to a host outside the network, or comes with an
  /// authority that is not a PEM certificate or without TLS.
  ///
  /// ```dart
  /// ValkeyUrl.parse('valkey://valkey:6379?pool=8', sharedBy: 4).pool; // 2
  /// ```
  factory ValkeyUrl.parse({
    required String raw,
    String variable = 'VALKEY_URL',
    String? certificateAuthority,
    int sharedBy = 1,
  }) {
    final answer = kitCall(
      op: _Op.parse,
      write: (arguments) => arguments
        ..text(raw)
        ..text(variable)
        ..optionalText(certificateAuthority)
        ..u32(sharedBy < 0 ? 0 : sharedBy),
    );
    final outcome = answer.u8();
    if (outcome == 0) return ValkeyUrl._(answer);
    final refused = answer.text();
    final expected = answer.text();
    answer.end();
    throw AddressRefusal(variable: refused, expected: expected, isForeignScheme: outcome == 2);
  }

  /// Whether [scheme] is one of an address of Valkey, `valkey`, `redis`,
  /// their TLS forms and each of them followed by `+sentinel` or
  /// `+cluster`, so that an address read for several brokers, such as
  /// `QUEUE_URL`, hands every one of them to [ValkeyUrl.parse].
  ///
  /// ```dart
  /// ValkeyUrl.speaks('valkeys+cluster'); // true
  /// ValkeyUrl.speaks('sqs'); // false
  /// ```
  static bool speaks(String scheme) => kitCall(op: _Op.speaks, write: (arguments) => arguments.text(scheme)).boolean();

  /// The host of the first of [nodes], the server itself for a
  /// [ValkeyTopology.server] address.
  String get host => nodes.first.host;

  /// The port of the first of [nodes].
  int get port => nodes.first.port;

  /// Whether [node], a server a Sentinel or a node of a cluster names at
  /// run time, may receive the credentials of this address: a host the
  /// address lists, a host inside the network of the server, a name in
  /// the domain of a listed name, or an address in the /24, or the /64 for
  /// IPv6, of a listed address.
  ///
  /// ```dart
  /// final url = ValkeyUrl.parse('valkeys+cluster://node-1.cache.example.com');
  /// url.trusts(const ValkeyNode(host: 'node-2.cache.example.com', port: 6379)); // true
  /// url.trusts(const ValkeyNode(host: 'attacker.test', port: 6379)); // false
  /// ```
  bool trusts(ValkeyNode node) => kitCall(
    op: _Op.trusts,
    write: (arguments) => arguments
      ..u64(handle)
      ..text(node.host)
      ..u32(node.port),
  ).boolean();

  /// This address with a single connection whose commands wait up to
  /// [timeout], for a client that waits on a command that blocks, such as
  /// the read of a queue, which would hold every command behind it.
  ValkeyUrl dedicated(Duration timeout) => _derive(
    (arguments) => arguments
      ..u8(0)
      ..u32(timeout.inMilliseconds),
  );

  /// The address of the one server [node], with the credentials, the
  /// database and the settings of this address.
  ///
  /// ```dart
  /// url.at(const ValkeyNode(host: '10.0.0.7', port: 6379)).topology; // ValkeyTopology.server
  /// ```
  ValkeyUrl at(ValkeyNode node) => _derive(
    (arguments) => arguments
      ..u8(1)
      ..text(node.host)
      ..u32(node.port),
  );

  /// The address of the Sentinel [node], with the credentials the
  /// Sentinels ask for, database 0 and a single connection.
  ValkeyUrl sentinelAt(ValkeyNode node) => _derive(
    (arguments) => arguments
      ..u8(2)
      ..text(node.host)
      ..u32(node.port),
  );

  /// The address Rust derives from this one, its form written by [form].
  ValkeyUrl _derive(void Function(KitWriter arguments) form) => ValkeyUrl._(
    kitCall(
      op: _Op.derive,
      write: (arguments) {
        arguments.u64(handle);
        form(arguments);
      },
    ),
  );
}

/// The operations of `engine_services::clients::valkey::ops` this file calls.
abstract final class _Op {
  /// `VALKEY_PARSE`.
  static const parse = 0x1010;

  /// `VALKEY_DERIVE`.
  static const derive = 0x1011;

  /// `VALKEY_TRUSTS`.
  static const trusts = 0x1012;

  /// `VALKEY_SPEAKS`.
  static const speaks = 0x1013;
}
