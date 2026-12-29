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

import 'dart:typed_data';

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';
import 'package:fiber_backend_services/src/engine/services/call/mailbox.dart';
import 'package:fiber_backend_services/src/engine/services/clients/valkey/valkey_client.dart';
import 'package:fiber_backend_services/src/engine/services/clients/valkey/valkey_exception.dart';
import 'package:fiber_backend_services/src/engine/wire.dart' show HeaderField;

/// The operations of `engine_services` this file calls.
abstract final class _Op {
  /// `IDEMPOTENCY_KEY`.
  static const int key = 0x1050;

  /// `IDEMPOTENCY_TAKE`.
  static const int take = 0x1051;

  /// `IDEMPOTENCY_SETTLE`.
  static const int settle = 0x1052;

  /// `IDEMPOTENCY_FORGET`.
  static const int forget = 0x1053;

  /// `IDEMPOTENCY_OPEN`.
  static const int open = 0x1054;

  /// `IDEMPOTENCY_CLAIM`.
  static const int claim = 0x1055;

  /// `IDEMPOTENCY_KEEP`.
  static const int keep = 0x1056;
}

/// Whether a write is kept under an `Idempotency-Key`, as
/// [IdempotencyKeys.check] decides it.
sealed class IdempotencyOpening {
  /// An opening.
  const IdempotencyOpening();
}

/// No key: the method does not write, the request carries no key, or no
/// Valkey is open. The route runs as for any request.
final class IdempotencyUnkeyed extends IdempotencyOpening {
  /// No key.
  const IdempotencyUnkeyed();
}

/// The key is empty or too long: the request is refused as invalid with
/// [message], on [field].
final class IdempotencyInvalid extends IdempotencyOpening {
  /// The message of the refusal.
  final String message;

  /// The field the refusal names, the header.
  final String field;

  /// The refusal of [message] on [field].
  const IdempotencyInvalid({required this.message, required this.field});
}

/// The write is kept under the entry [key].
final class IdempotencyKeyed extends IdempotencyOpening {
  /// The key of the entry in Valkey.
  final String key;

  /// The entry [key].
  const IdempotencyKeyed(this.key);
}

/// What a send of a key gets, as [IdempotencyKeys.claim] decides it.
sealed class IdempotencyClaim {
  /// A claim.
  const IdempotencyClaim();
}

/// The key is taken: the route runs, then its answer goes to
/// [IdempotencyKeys.keptHeaders].
final class IdempotencyRun extends IdempotencyClaim {
  /// The route runs.
  const IdempotencyRun();
}

/// The key cannot be used now: a conflict with [message].
final class IdempotencyConflict extends IdempotencyClaim {
  /// The message of the conflict.
  final String message;

  /// The conflict of [message].
  const IdempotencyConflict(this.message);
}

/// The answer kept for the same body, to send again as it is.
final class IdempotencyReplayed extends IdempotencyClaim {
  /// The status of the answer.
  final int status;

  /// The headers of the answer, the values of a name together, marked
  /// `idempotent-replayed: true`.
  final Map<String, List<String>> headers;

  /// The body of the answer.
  final Uint8List answer;

  /// The answer of [status], [headers] and [answer].
  const IdempotencyReplayed({required this.status, required this.headers, required this.answer});
}

/// What a send of an idempotency key finds.
sealed class IdempotencyEntry {
  /// An entry.
  const IdempotencyEntry();
}

/// The key was free, and this send took it: the route runs.
final class IdempotencyTaken extends IdempotencyEntry {
  /// The key taken.
  const IdempotencyTaken();
}

/// A send of the key runs on some instance, or its entry cannot be read.
final class IdempotencyHandling extends IdempotencyEntry {
  /// A send under way.
  const IdempotencyHandling();
}

/// The key was answered for another body.
final class IdempotencyOtherBody extends IdempotencyEntry {
  /// Another body.
  const IdempotencyOtherBody();
}

/// The key was answered for the same body: the answer to send again.
final class IdempotencyReplay extends IdempotencyEntry {
  /// The status of the answer.
  final int status;

  /// The headers, in the order they were kept, each value as text.
  final List<HeaderField> headers;

  /// The body of the answer.
  final Uint8List answer;

  /// The answer of [status], [headers] and [answer].
  const IdempotencyReplay({required this.status, required this.headers, required this.answer});
}

/// The answers kept in a Valkey, through [client], for the writes sent
/// with an `Idempotency-Key`: the key of an entry, its two texts and their
/// reading, written once in Rust so that every instance, in either
/// language, replays the same answer.
///
/// An entry is `{"state":"handling","body":...}` while the first send
/// runs, then `{"state":"done","body":...,"status":...,"headers":{...},
/// "answer":...}`. The host hashes the body and runs the route; taking a
/// key reads the entry in the same call when it is already held.
///
/// Each method throws a [ValkeyCommandFailure] when Valkey refuses a
/// command, a [ValkeyUnavailable] when it cannot be reached, and a
/// [StateError] once the client is closed.
///
/// ```dart
/// final keys = IdempotencyKeys(client);
/// final key = keys.keyOf(prefix: 'app:', account: '42', address: '203.0.113.7', method: 'POST', target: '/orders?', presented: 'k-1');
/// switch (await keys.take(key: key, fingerprint: fingerprint)) { ... }
/// ```
final class IdempotencyKeys {
  /// The client the commands run on.
  final ValkeyClient client;

  /// The keys kept through [client].
  const IdempotencyKeys(this.client);

  /// The key of the entry of [presented], sent by the caller signed in as
  /// [account], or from [address] when it is not, for [method] on
  /// [target], the path then `?` then the query.
  String keyOf({
    required String prefix,
    required String? account,
    required String address,
    required String method,
    required String target,
    required String presented,
  }) => kitCall(
    op: _Op.key,
    write: (arguments) => arguments
      ..text(prefix)
      ..optionalText(account)
      ..text(address)
      ..text(method)
      ..text(target)
      ..text(presented),
  ).text();

  /// Whether a write is kept under a key: the request of [method] on
  /// [path] and [query] that carries [presented] as its `Idempotency-Key`,
  /// from [account] when it proved one, from the address [ip] the scope of
  /// the request read, or else from [peer], with the [prefix] of the open
  /// Valkey, null when none is open.
  ///
  /// ```dart
  /// IdempotencyKeys.check(method: 'GET', presented: 'k', prefix: '', path: '/', query: ''); // IdempotencyUnkeyed
  /// ```
  static IdempotencyOpening check({
    required String method,
    required String? presented,
    required String? prefix,
    required String path,
    required String query,
    String? account,
    String? ip,
    String? peer,
  }) {
    final answer = kitCall(
      op: _Op.open,
      write: (arguments) => arguments
        ..text(method)
        ..optionalText(presented)
        ..optionalText(prefix)
        ..optionalText(account)
        ..optionalText(ip)
        ..optionalText(peer)
        ..text(path)
        ..text(query),
    );
    final opening = switch (answer.u8()) {
      0 => const IdempotencyUnkeyed(),
      1 => IdempotencyInvalid(message: answer.text(), field: answer.text()),
      _ => IdempotencyKeyed(answer.text()),
    };
    answer.end();
    return opening;
  }

  /// The headers to keep with an answer of [status], of [length] bytes when
  /// it is known before it is read, and of [headers]; null when the answer
  /// is not kept: a status of 500 or more, a stream, a body over 1 MiB, or
  /// a `Cache-Control` that says `no-store`. `Set-Cookie` is never kept.
  ///
  /// ```dart
  /// IdempotencyKeys.keptHeaders(status: 503, length: 2, headers: {}); // null
  /// ```
  static List<MapEntry<String, String>>? keptHeaders({
    required int status,
    required int? length,
    required Map<String, List<String>> headers,
  }) {
    final answer = kitCall(
      op: _Op.keep,
      write: (arguments) {
        arguments.u32(status);
        if (length == null) {
          arguments.u8(0);
        } else {
          arguments
            ..u8(1)
            ..u64(length);
        }
        arguments.u32(headers.length);
        for (final MapEntry(key: name, value: values) in headers.entries) {
          arguments
            ..text(name)
            ..texts(values);
        }
      },
    );
    final kept = answer.u8() == 0
        ? null
        : [for (var count = answer.u32(); count > 0; count--) MapEntry(answer.text(), answer.text())];
    answer.end();
    return kept;
  }

  /// Takes [key] for a send of the body of digest [fingerprint], and says
  /// what the send gets: the route runs, a conflict, or the answer kept,
  /// one kept with `Cache-Control: no-store` being forgotten and the key
  /// taken again.
  Future<IdempotencyClaim> claim(String key, String fingerprint) => _call(
    op: _Op.claim,
    key: key,
    write: (arguments) => arguments.text(fingerprint),
    read: (answer) => switch (answer.u8()) {
      0 => const IdempotencyRun(),
      1 => IdempotencyConflict(answer.text()),
      _ => IdempotencyReplayed(
        status: answer.u32(),
        headers: {
          for (var count = answer.u32(); count > 0; count--) answer.text(): answer.texts(),
        },
        answer: answer.bytes(),
      ),
    },
  );

  /// Takes [key] for a first send of the body of digest [fingerprint], or
  /// reads what its entry already holds.
  Future<IdempotencyEntry> take({required String key, required String fingerprint}) => _call(
    op: _Op.take,
    key: key,
    write: (arguments) => arguments.text(fingerprint),
    read: (answer) => switch (answer.u8()) {
      0 => const IdempotencyTaken(),
      2 => const IdempotencyOtherBody(),
      3 => IdempotencyReplay(
        status: answer.u32(),
        headers: [
          for (var count = answer.u32(); count > 0; count--) HeaderField(name: answer.text(), value: answer.text()),
        ],
        answer: answer.bytes(),
      ),
      _ => const IdempotencyHandling(),
    },
  );

  /// Keeps the answer [status], [headers] and [answer] of the body of
  /// digest [fingerprint] under [key] for a day.
  Future<void> settle({
    required String key,
    required String fingerprint,
    required int status,
    required List<HeaderField> headers,
    required List<int> answer,
  }) => _call(
    op: _Op.settle,
    key: key,
    write: (arguments) {
      arguments
        ..text(fingerprint)
        ..u32(status)
        ..u32(headers.length);
      for (final field in headers) {
        arguments
          ..text(field.name)
          ..text(field.value);
      }
      arguments.bytes(answer);
    },
    read: (_) {},
  );

  /// Lets go of [key], so that the next send runs again.
  Future<void> forget(String key) => _call(op: _Op.forget, key: key, write: (_) {}, read: (_) {});

  /// The value [read] reads from the answer of [op] on [key], the client
  /// and the key first, then what [write] writes.
  Future<T> _call<T>({
    required int op,
    required String key,
    required void Function(KitWriter arguments) write,
    required T Function(KitReader answer) read,
  }) async {
    final answer = await ServiceMailbox.call(op, (arguments) {
      arguments
        ..u64(client.handle)
        ..text(key);
      write(arguments);
    });
    final code = answer.u8();
    if (code != 0) {
      final message = answer.text();
      if (code == 1) throw ValkeyCommandFailure(message);
      if (code == 2) throw ValkeyUnavailable(message);
      throw StateError(message);
    }
    final value = read(answer);
    answer.end();
    return value;
  }
}
