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
import 'package:fiber_backend_services/src/engine/services/call/mailbox.dart';
import 'package:fiber_backend_services/src/engine/services/clients/valkey/valkey_client.dart';
import 'package:fiber_backend_services/src/engine/services/clients/valkey/valkey_exception.dart';

/// The operations of the locks of the cache store, `0x20B0` to `0x20BF`.
abstract final class _Op {
  /// `VALKEY_STORE_PREFIX`.
  static const int prefix = 0x20B0;

  /// `VALKEY_STORE_CLAIM`.
  static const int claim = 0x20B1;

  /// `VALKEY_STORE_CLAIM_OR_KEEP`.
  static const int claimOrKeep = 0x20B2;

  /// `VALKEY_STORE_RELEASE`.
  static const int release = 0x20B3;

  /// `VALKEY_STORE_EXTEND`.
  static const int extend = 0x20B4;

  /// `VALKEY_STORE_RELEASE_AFTER`.
  static const int releaseAfter = 0x20B5;
}

/// Whether [prefix] is the prefix of a store: at most 16 lowercase
/// letters, digits or dashes, the shape of the prefix of the address of
/// the queues.
///
/// ```dart
/// isValkeyStorePrefix('staging-'); // true
/// isValkeyStorePrefix('Staging'); // false
/// ```
bool isValkeyStorePrefix(String prefix) {
  final answer = kitCall(op: _Op.prefix, write: (arguments) => arguments.text(prefix));
  final isAcceptable = answer.boolean();
  answer.end();
  return isAcceptable;
}

/// The locks of a cache store in a Valkey, through [client], each key
/// under [prefix]: one command of the services for each call, its script
/// sent by its digest.
///
/// A lock is released or extended by a script that checks its token and
/// acts in one step, so that a holder whose lease ran out never frees nor
/// extends a lock another holder took since; [claimOrKeep] lets the token
/// that holds a lock through again. Holds are sent in whole milliseconds
/// toward zero, lifetimes in whole seconds rounded up, at least one.
///
/// Each method throws a [ValkeyCommandFailure] when Valkey refuses the
/// command, a [ValkeyUnavailable] when Valkey cannot be reached, and a
/// [StateError] once the client is closed.
///
/// ```dart
/// final locks = ValkeyStoreLocks(client: client, prefix: 'app-');
/// await locks.claimOrKeep('q:unique:mail:42', jobId, hold: const Duration(hours: 1)); // true
/// ```
final class ValkeyStoreLocks {
  /// The client the commands run on.
  final ValkeyClient client;

  /// What every key starts with.
  final String prefix;

  /// The locks under [prefix], through [client].
  const ValkeyStoreLocks({required this.client, required this.prefix});

  /// Takes the lock [key] for [token] for [hold] when it is free, and
  /// answers whether it did.
  Future<bool> claim({required String key, required String token, required Duration hold}) =>
      _call(op: _Op.claim, key: key, token: token, write: (arguments) => arguments.i64(hold.inMicroseconds));

  /// Takes the lock [key] for [token] for [hold] when it is free, or keeps
  /// it, its expiry unchanged, when [token] holds it already; answers
  /// whether [token] holds it.
  Future<bool> claimOrKeep(String key, String token, {required Duration hold}) =>
      _call(op: _Op.claimOrKeep, key: key, token: token, write: (arguments) => arguments.i64(hold.inMicroseconds));

  /// Frees the lock [key] while [token] holds it, and answers whether it
  /// did.
  Future<bool> release({required String key, required String token}) =>
      _call(op: _Op.release, key: key, token: token, write: (_) {});

  /// Sets the lease of the lock [key] to [hold] while [token] holds it, and
  /// answers whether it did.
  Future<bool> extend({required String key, required String token, required Duration hold}) =>
      _call(op: _Op.extend, key: key, token: token, write: (arguments) => arguments.i64(hold.inMicroseconds));

  /// While [token] holds the lock [key], writes [value] at [entry] for
  /// [ttl] and frees the lock, in one script; answers whether it did.
  Future<bool> releaseAfter({
    required String key,
    required String token,
    required String entry,
    required String value,
    required Duration ttl,
  }) => _call(
    op: _Op.releaseAfter,
    key: key,
    token: token,
    write: (arguments) => arguments
      ..text(entry)
      ..text(value)
      ..i64(ttl.inMicroseconds),
  );

  Future<bool> _call({
    required int op,
    required String key,
    required String token,
    required void Function(KitWriter arguments) write,
  }) async {
    final answer = await ServiceMailbox.call(op, (arguments) {
      arguments
        ..u64(client.handle)
        ..text(prefix)
        ..text(key)
        ..text(token);
      write(arguments);
    });
    final code = answer.u8();
    if (code != 0) {
      final message = answer.text();
      if (code == 1) throw ValkeyCommandFailure(message);
      if (code == 2) throw ValkeyUnavailable(message);
      throw StateError(message);
    }
    final isDone = answer.boolean();
    answer.end();
    return isDone;
  }
}
