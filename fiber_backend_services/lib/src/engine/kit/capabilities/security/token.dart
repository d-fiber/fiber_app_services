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

/// The one-time tokens as the kit makes and judges them, the same in
/// every language: the codes of six digits, the links and tickets
/// `<id>.<secret>`, and the challenges a passkey signs.
///
/// A token is a row that keeps only the HMAC-SHA256 of its secret under
/// the token secret of the server. [issueToken] makes one; a [TokenSpend]
/// judges one guess at it, step by step, while the host reads and writes
/// the rows. Times keep their microseconds, as Postgres keeps them.
///
/// ```dart
/// final issued = issueToken(TokenKind.code, purpose: 'emailSignIn', key: key, now: Clock.now());
/// final spend = TokenSpend.link('nodot', purposes: const ['passwordReset'], key: key, now: Clock.now());
/// try {
///   spend.next(const TokenSpendAnswer.nothing()); // TokenSpendRefuse
/// } finally {
///   spend.close();
/// }
/// ```
library;

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';
import 'package:meta/meta.dart';

/// The numbers of the operations of the one-time tokens.
abstract final class _Op {
  /// Makes a token.
  static const int issue = 0x2801;

  /// Makes a decoy identifier.
  static const int decoy = 0x2802;

  /// Opens a guess, answering its handle.
  static const int open = 0x2803;

  /// Gives the answer to the last step and takes the next one.
  static const int next = 0x2804;
}

/// What a new token is.
enum TokenKind {
  /// A code of six digits, named by a challenge identifier.
  code,

  /// A link or a ticket, `<id>.<secret>`.
  link,

  /// A challenge a passkey signs or an identity token carries, found by
  /// the start of its own SHA-256.
  challenge,
}

/// A new token, for the host to write.
@immutable
final class IssuedToken {
  /// The identifier of its row.
  final String id;

  /// The HMAC-SHA256 of its secret, in lower-case hexadecimal.
  final String secretHash;

  /// When it ends.
  final DateTime expiresAt;

  /// What its holder is handed: the code, `<id>.<secret>`, or the
  /// challenge.
  final String presented;

  /// The token [id], keeping [secretHash], ending at [expiresAt], whose
  /// holder is handed [presented].
  const IssuedToken({required this.id, required this.secretHash, required this.expiresAt, required this.presented});
}

/// A new token of [kind] for [purpose], the name its rows keep, whose
/// secret is keyed with [key], made at [now].
///
/// Throws a `KitFailure` for a purpose the kit does not know.
///
/// ```dart
/// final issued = issueToken(TokenKind.link, purpose: 'passwordReset', key: key, now: Clock.now());
/// issued.presented.startsWith('${issued.id}.'); // true
/// ```
IssuedToken issueToken(TokenKind kind, {required String purpose, required List<int> key, required DateTime now}) {
  final issued = kitCall(
    op: _Op.issue,
    write: (arguments) => arguments
      ..u8(kind.index)
      ..text(purpose)
      ..bytes(key)
      ..i64(now.microsecondsSinceEpoch),
  );
  return IssuedToken(
    id: issued.text(),
    secretHash: issued.text(),
    expiresAt: _time(issued),
    presented: issued.text(),
  );
}

/// An identifier shaped like the one of a code, which names no token.
///
/// ```dart
/// tokenDecoy().length; // 22
/// ```
String tokenDecoy() => kitCall(op: _Op.decoy, write: (_) {}).text();

/// What the host answers to the last step of a [TokenSpend].
///
/// ```dart
/// spend.next(const TokenSpendAnswer.removed(isRemoved: true));
/// ```
@immutable
final class TokenSpendAnswer {
  /// The number of the answer.
  final int _code;

  /// The HMAC of the secret of the row.
  final String? _hash;

  /// The attempts of the row.
  final int _attempts;

  /// The purpose of the ticket.
  final String _purpose;

  /// The role of the ticket.
  final String _role;

  /// The device of the ticket.
  final String? _deviceKey;

  /// When the ticket ends.
  final DateTime? _expiresAt;

  /// Whether the removal removed one row.
  final bool _isRemoved;

  /// Nothing to say: the first call.
  const TokenSpendAnswer.nothing() : this._(code: 0);

  /// No row was found or changed.
  const TokenSpendAnswer.missing() : this._(code: 1);

  /// The row a [TokenSpendReserve] changed: the HMAC of its secret unless
  /// the row was read without it, and its [attempts], the one just taken
  /// included.
  const TokenSpendAnswer.reserved({required String? secretHash, required int attempts})
    : this._(code: 2, hash: secretHash, attempts: attempts);

  /// The ticket a [TokenSpendFind] read: its [purpose], role, device,
  /// attempts, end and the HMAC of its secret unless not read.
  const TokenSpendAnswer.found({
    required String purpose,
    required String role,
    required String? deviceKey,
    required int attempts,
    required DateTime expiresAt,
    required String? secretHash,
  }) : this._(
         code: 3,
         purpose: purpose,
         role: role,
         deviceKey: deviceKey,
         attempts: attempts,
         expiresAt: expiresAt,
         hash: secretHash,
       );

  /// The [attempts] of the ticket after a [TokenSpendMiss].
  const TokenSpendAnswer.missed({required int attempts}) : this._(code: 4, attempts: attempts);

  /// Whether the [TokenSpendRemove] removed exactly one row.
  const TokenSpendAnswer.removed({required bool isRemoved}) : this._(code: 5, isRemoved: isRemoved);

  const TokenSpendAnswer._({
    required this._code,
    this._hash,
    this._attempts = 0,
    this._purpose = '',
    this._role = '',
    this._deviceKey,
    this._expiresAt,
    this._isRemoved = false,
  });

  /// Writes this answer, as the kit reads it.
  void _write(KitWriter arguments) {
    arguments.u8(_code);
    switch (_code) {
      case 2:
        arguments
          ..optionalText(_hash)
          ..i64(_attempts);
      case 3:
        arguments
          ..text(_purpose)
          ..text(_role)
          ..optionalText(_deviceKey)
          ..i64(_attempts)
          ..i64(_expiresAt!.microsecondsSinceEpoch)
          ..optionalText(_hash);
      case 4:
        arguments.i64(_attempts);
      case 5:
        arguments.u8(_isRemoved ? 1 : 0);
    }
  }
}

/// What the host does next for a [TokenSpend].
sealed class TokenSpendStep {
  /// A step of a guess.
  const TokenSpendStep();
}

/// Adds one attempt to the token [id], in the statement that finds it,
/// where its purpose is one of [purposes], its role is [role] when given,
/// its device is [deviceKey] (null: it has none), it has spent fewer than
/// [belowAttempts] and it ends after [after], and reads the row back;
/// answer [TokenSpendAnswer.reserved] or [TokenSpendAnswer.missing].
final class TokenSpendReserve extends TokenSpendStep {
  /// The identifier of the token.
  final String id;

  /// The purposes it may have.
  final List<String> purposes;

  /// The role it must have, if any.
  final String? role;

  /// The device it must be held by, or null for a token held by no device.
  final String? deviceKey;

  /// The attempts it must have spent fewer of.
  final int belowAttempts;

  /// The instant it must end after.
  final DateTime after;

  /// Reserves an attempt on the token [id].
  const TokenSpendReserve({
    required this.id,
    required this.purposes,
    required this.role,
    required this.deviceKey,
    required this.belowAttempts,
    required this.after,
  });
}

/// Reads the ticket [id]; answer [TokenSpendAnswer.found] or
/// [TokenSpendAnswer.missing].
final class TokenSpendFind extends TokenSpendStep {
  /// The identifier of the ticket.
  final String id;

  /// Reads the ticket [id].
  const TokenSpendFind(this.id);
}

/// Adds one attempt to the ticket [id]; answer [TokenSpendAnswer.missed]
/// with its attempts after, or [TokenSpendAnswer.missing] when no row
/// changed.
final class TokenSpendMiss extends TokenSpendStep {
  /// The identifier of the ticket.
  final String id;

  /// Counts a miss on the ticket [id].
  const TokenSpendMiss(this.id);
}

/// Removes the token [id]; answer [TokenSpendAnswer.removed].
final class TokenSpendRemove extends TokenSpendStep {
  /// The identifier of the token.
  final String id;

  /// Removes the token [id].
  const TokenSpendRemove(this.id);
}

/// The guess holds: the token is the row read.
final class TokenSpendAccept extends TokenSpendStep {
  /// Accepts the guess.
  const TokenSpendAccept();
}

/// The guess is refused.
final class TokenSpendRefuse extends TokenSpendStep {
  /// Refuses the guess.
  const TokenSpendRefuse();
}

/// One guess at a token, step by step, in the kit.
///
/// Each [next] takes the answer to the last step and gives the next one,
/// until [TokenSpendAccept] or [TokenSpendRefuse]; [close] frees it in the
/// kit, which a collection of the object also does.
final class TokenSpend {
  /// The handle of the guess in the kit.
  final int _handle;

  /// Whether [close] ran.
  bool _isClosed = false;

  /// A guess at the token [id] with its [secret], a code or the secret of
  /// a link, of one of [purposes], of [role] when given, held by
  /// [deviceKey] (null: by no device), keyed with [key], at [now].
  factory TokenSpend.secret({
    required String id,
    required String secret,
    required List<String> purposes,
    required List<int> key,
    required DateTime now,
    String? role,
    String? deviceKey,
  }) => TokenSpend._open(
    presented: (arguments) => arguments
      ..u8(0)
      ..text(id)
      ..text(secret),
    purposes: purposes,
    role: role,
    deviceKey: deviceKey,
    key: key,
    now: now,
  );

  /// A guess presenting the [link] `<id>.<secret>`, as [TokenSpend.secret]
  /// does once it is split at its first dot.
  factory TokenSpend.link({
    required String link,
    required List<String> purposes,
    required List<int> key,
    required DateTime now,
    String? role,
    String? deviceKey,
  }) => TokenSpend._open(
    presented: (arguments) => arguments
      ..u8(1)
      ..text(link),
    purposes: purposes,
    role: role,
    deviceKey: deviceKey,
    key: key,
    now: now,
  );

  /// A guess presenting the [challenge] a passkey signed or an identity
  /// token carried, whose token is found by the start of its SHA-256.
  factory TokenSpend.challenge({
    required String challenge,
    required List<String> purposes,
    required List<int> key,
    required DateTime now,
    String? role,
    String? deviceKey,
  }) => TokenSpend._open(
    presented: (arguments) => arguments
      ..u8(2)
      ..text(challenge),
    purposes: purposes,
    role: role,
    deviceKey: deviceKey,
    key: key,
    now: now,
  );

  /// A check of the [ticket] `<id>.<secret>`, which a right secret leaves
  /// in place.
  factory TokenSpend.ticket({
    required String ticket,
    required List<String> purposes,
    required List<int> key,
    required DateTime now,
    String? role,
    String? deviceKey,
  }) => TokenSpend._open(
    presented: (arguments) => arguments
      ..u8(3)
      ..text(ticket),
    purposes: purposes,
    role: role,
    deviceKey: deviceKey,
    key: key,
    now: now,
  );

  factory TokenSpend._open({
    required void Function(KitWriter arguments) presented,
    required List<String> purposes,
    required String? role,
    required String? deviceKey,
    required List<int> key,
    required DateTime now,
  }) => TokenSpend._(
    kitCall(
      op: _Op.open,
      write: (arguments) {
        presented(arguments);
        arguments
          ..texts(purposes)
          ..optionalText(role)
          ..optionalText(deviceKey)
          ..bytes(key)
          ..i64(now.microsecondsSinceEpoch);
      },
    ).u64(),
  );

  TokenSpend._(this._handle) {
    kitHandles.attach(this, _handle, detach: this);
  }

  /// Takes [answer] to the last step and gives the next one.
  ///
  /// Throws a `KitFailure` when the answer is not one the last step asks
  /// for, or when the guess is judged, and a [StateError] once closed.
  TokenSpendStep next(TokenSpendAnswer answer) {
    if (_isClosed) throw StateError('The token spend is closed.');
    final step = kitCall(
      op: _Op.next,
      write: (arguments) {
        arguments.u64(_handle);
        answer._write(arguments);
      },
    );
    return switch (step.u8()) {
      0 => TokenSpendReserve(
        id: step.text(),
        purposes: step.texts(),
        role: step.optionalText(),
        deviceKey: step.optionalText(),
        belowAttempts: step.i64(),
        after: _time(step),
      ),
      1 => TokenSpendFind(step.text()),
      2 => TokenSpendMiss(step.text()),
      3 => TokenSpendRemove(step.text()),
      4 => const TokenSpendAccept(),
      _ => const TokenSpendRefuse(),
    };
  }

  /// Frees the guess in the kit; a second call does nothing.
  void close() {
    if (_isClosed) return;
    _isClosed = true;
    kitHandles.detach(this);
    kitRelease(_handle);
  }
}

/// The instant of the next `i64` of [reader], in microseconds.
DateTime _time(KitReader reader) => DateTime.fromMicrosecondsSinceEpoch(reader.i64(), isUtc: true);
