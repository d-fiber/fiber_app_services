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

import 'dart:convert';

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';
import 'package:fiber_backend_services/src/engine/services/call/mailbox.dart';
import 'package:fiber_backend_services/src/engine/services/clients/valkey/valkey_exception.dart';
import 'package:fiber_backend_services/src/engine/services/clients/valkey/valkey_url.dart';
import 'package:meta/meta.dart';

/// The number of hash slots a cluster divides its keys among, 16384.
const int valkeySlotCount = 16384;

/// A client of Valkey, which sends commands and answers their replies,
/// whatever the servers behind its address: one server, the master a group
/// of Sentinels names, or a cluster.
///
/// The client runs in Rust (`fiber_scribe_core/services`): it pipelines the
/// commands on a small pool of connections, follows the Sentinels to the
/// master, sends each command of a cluster to the node of its slot and
/// follows `MOVED` and `ASK`, and reads the bytes of Valkey as those of a
/// peer it does not control. Each command waits in Rust, and its reply
/// comes back through the mailbox of the isolate, so the isolate serves
/// other requests meanwhile and needs no server to do it.
///
/// A reply is decoded as RESP2 describes: a `String`, an `int`, a `List`
/// or null, and an error inside an array a [ValkeyCommandFailure] value. An
/// error Valkey answers throws a [ValkeyCommandFailure], and a connection
/// that breaks or a reply that comes too late a [ValkeyUnavailable]. A
/// command that blocks gets a client of its own, on
/// [ValkeyUrl.dedicated].
///
/// ```dart
/// final client = await ValkeyClient.initialize(ValkeyUrl.parse('valkey://valkey:6379'));
/// final value = await client.command(['GET', 'key']);
/// final replies = await client.pipeline([
///   ['INCR', 'visits'],
///   ['EXPIRE', 'visits', 60],
/// ]);
/// await client.dispose();
/// ```
final class ValkeyClient {
  /// How many times a command to a cluster follows a `MOVED` or an `ASK`
  /// before its error is thrown, 5.
  static const int maxRedirects = 5;

  /// Where the connections go.
  final ValkeyUrl url;

  /// The number of the client in Rust.
  final int _handle;
  bool _isDisposed = false;

  ValkeyClient._(this.url)
    : _handle = kitCall(
        op: _Op.client,
        write: (arguments) => arguments.u64(url.handle),
      ).u64() {
    kitHandles.attach(this, _handle);
  }

  /// The client of [url], ready; no connection opens before the first
  /// command.
  static Future<ValkeyClient> initialize(ValkeyUrl url) async => ValkeyClient._(url);

  /// The number of the client in Rust, which the operations of the
  /// services that run their own commands on this client, such as the
  /// rate limits, name it by.
  @internal
  int get handle => _handle;

  /// Sends [command] and answers its reply.
  ///
  /// Each argument is a `String`, sent as its UTF-8 bytes, an `int`, sent
  /// as its decimal digits, or bytes. Fails with an [ArgumentError] for an
  /// argument of another type, a [ValkeyCommandFailure] when Valkey answers
  /// an error, a [ValkeyUnavailable] when the connection breaks or the
  /// reply comes too late, and a [StateError] once the client is disposed of.
  Future<Object?> command(List<Object> command) async {
    final answer = await ServiceMailbox.call(
      _Op.command,
      (arguments) => _writeCommand(arguments: arguments..u64(_handle), command: command),
    );
    final outcome = _readOutcome(answer);
    answer.end();
    if (outcome.failure case final failure?) _throw(failure);
    return outcome.reply;
  }

  /// Sends every one of [commands] without waiting between them, and
  /// answers their replies in order.
  ///
  /// The commands that touch the same key run in the order of the list,
  /// on one connection, in one round trip to each server they reach. A
  /// command that fails makes the returned future fail with the first
  /// failure of the list; the others have still run. It is no transaction:
  /// another client's command may run between two of them.
  Future<List<Object?>> pipeline(List<List<Object>> commands) async {
    if (commands.isEmpty) return const [];
    final answer = await ServiceMailbox.call(_Op.pipeline, (
      arguments,
    ) {
      arguments
        ..u64(_handle)
        ..u32(commands.length);
      for (final command in commands) {
        _writeCommand(arguments: arguments, command: command);
      }
    });
    final count = answer.u32();
    final replies = <Object?>[];
    Object? failure;
    for (var index = 0; index < count; index++) {
      final outcome = _readOutcome(answer);
      replies.add(outcome.reply);
      failure ??= outcome.failure;
    }
    answer.end();
    if (failure != null) _throw(failure);
    return replies;
  }

  /// Whether [dispose] ran.
  bool get isDisposed => _isDisposed;

  /// Closes every connection; every command afterwards throws a
  /// [StateError]. Does nothing the second time.
  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    kitCall(op: _Op.dispose, write: (arguments) => arguments.u64(_handle));
  }
}

/// The hash slot of [key] in a Valkey cluster, 0 to 16383: the CRC16 of
/// the key, or of its hash tag, the bytes between its first `{` and the
/// next `}` when at least one lies between, modulo 16384.
///
/// [key] is a `String`, hashed as its UTF-8 bytes, an `int`, hashed as its
/// decimal digits, or bytes.
///
/// ```dart
/// valkeyKeySlot('123456789'); // 12739
/// valkeyKeySlot('{user:42}:a') == valkeyKeySlot('{user:42}:b'); // true
/// ```
int valkeyKeySlot(Object key) => kitCall(
  op: _Op.keySlot,
  write: (arguments) => arguments.bytes(_bytesOf(key)),
).u32();

/// The slot every key of [command] belongs to, or null for a command that
/// touches no key, as the cluster client routes it.
///
/// Throws a [ValkeyCommandFailure] with the `CROSSSLOT` code Valkey itself
/// answers when the keys fall in several slots, and one for a command that
/// acts on a single node, such as `SCAN` or `FLUSHDB`.
///
/// ```dart
/// valkeyCommandSlot(['GET', '123456789']); // 12739
/// valkeyCommandSlot(['PING']); // null
/// ```
int? valkeyCommandSlot(List<Object> command) {
  final answer = kitCall(
    op: _Op.commandSlot,
    write: (arguments) => _writeCommand(arguments: arguments, command: command),
  );
  return switch (answer.u8()) {
    0 => null,
    1 => answer.u32(),
    _ => throw ValkeyCommandFailure(answer.text()),
  };
}

/// Writes [command] to [arguments]: its count, then each argument as
/// bytes.
void _writeCommand({required KitWriter arguments, required List<Object> command}) {
  arguments.u32(command.length);
  for (final argument in command) {
    arguments.bytes(_bytesOf(argument));
  }
}

/// The bytes Valkey reads for [argument]: the UTF-8 of a `String`, the
/// decimal digits of an `int`, or the bytes themselves.
///
/// Throws an [ArgumentError] for an argument of another type.
List<int> _bytesOf(Object argument) => switch (argument) {
  final String text => utf8.encode(text),
  final int number => ascii.encode('$number'),
  final List<int> raw => raw,
  _ => throw ArgumentError.value(
    argument.runtimeType,
    'arguments',
    'must be String, int or bytes',
  ),
};

/// The outcome [answer] reads next: its reply, or what it failed with, a
/// [ValkeyCommandFailure], a [ValkeyUnavailable] or a [StateError].
_Outcome _readOutcome(KitReader answer) => switch (answer.u8()) {
  0 => _Outcome(reply: _readReply(answer)),
  1 => _Outcome(reply: null, failure: ValkeyCommandFailure(answer.text())),
  2 => _Outcome(reply: null, failure: ValkeyUnavailable(answer.text())),
  _ => _Outcome(reply: null, failure: StateError(answer.text())),
};

/// The outcome of one command: its reply, or what it failed with.
final class _Outcome {
  /// The reply, null when the command failed.
  final Object? reply;

  /// What the command failed with, or null when it answered.
  final Object? failure;

  const _Outcome({required this.reply, this.failure});
}

/// Throws [failure], a failure [_readOutcome] read.
Never _throw(Object failure) => switch (failure) {
  final ValkeyException exception => throw exception,
  final StateError error => throw error,
  _ => throw StateError('$failure'),
};

/// The reply [answer] reads next: null, an `int`, a `String`, a `List` of
/// replies, or the [ValkeyCommandFailure] of an error inside an array.
Object? _readReply(KitReader answer) => switch (answer.u8()) {
  0 => null,
  1 => answer.i64(),
  2 => answer.text(),
  3 => [for (var count = answer.u32(); count > 0; count--) _readReply(answer)],
  _ => ValkeyCommandFailure(answer.text()),
};

/// The operations of `engine_services::clients::valkey::ops` this file calls.
abstract final class _Op {
  /// `VALKEY_KEY_SLOT`.
  static const keySlot = 0x1014;

  /// `VALKEY_COMMAND_SLOT`.
  static const commandSlot = 0x1015;

  /// `VALKEY_CLIENT`.
  static const client = 0x1020;

  /// `VALKEY_DISPOSE`.
  static const dispose = 0x1021;

  /// `VALKEY_COMMAND`.
  static const command = 0x1022;

  /// `VALKEY_PIPELINE`.
  static const pipeline = 0x1023;
}
