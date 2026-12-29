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

/// The refresh of a session as the kit judges it, the same in every
/// language: which refresh token opens new tokens, which one is a retry
/// answered the same, and which one proves the session stolen.
///
/// A refresh token reads `<session>.<secret>`, and the secrets of a session
/// form a chain: each one is the HMAC-SHA256 of the one before under the
/// refresh key. The host reads and writes the session table, asks the role
/// of the account, logs and signs the access token; [SessionRefresh] says
/// what to do at each step. Times keep their microseconds, as Postgres
/// keeps them.
///
/// ```dart
/// final refresh = SessionRefresh(presented: token, key: keys.refresh, now: Clock.now());
/// try {
///   var step = refresh.next(const SessionRefreshAnswer.nothing());
///   while (step is SessionRefreshFind) {
///     step = refresh.next(const SessionRefreshAnswer.missing());
///   }
/// } finally {
///   refresh.close();
/// }
/// ```
library;

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';
import 'package:meta/meta.dart';

/// The numbers of the operations of the refresh of a session.
abstract final class _Op {
  /// Opens a refresh, answering its handle.
  static const int open = 0x2701;

  /// Gives the answer to the last step and takes the next one.
  static const int next = 0x2702;

  /// Sets up the sessions an instance knows are alive, answering its handle.
  static const int aliveInitialize = 0x2703;

  /// Whether a session is trusted without a read.
  static const int aliveCheck = 0x2704;

  /// Takes what the read of a session found.
  static const int aliveSettle = 0x2705;

  /// Records a refresh that turned the secret.
  static const int aliveSeen = 0x2706;

  /// Forgets one session, or all of them.
  static const int aliveForget = 0x2707;

  /// Judges whether a session is recent.
  static const int recent = 0x2708;

  /// Draws the first secret of a session.
  static const int secretNew = 0x2709;
}

/// What the host answers to the last step of a [SessionRefresh].
///
/// ```dart
/// refresh.next(const SessionRefreshAnswer.turned(isTurned: true));
/// ```
@immutable
final class SessionRefreshAnswer {
  /// The number of the answer.
  final int _code;

  /// The account or the role.
  final String? _text;

  /// The digest of the current secret.
  final String? _hash;

  /// When the secret last turned and when the session ends.
  final List<DateTime> _times;

  /// Whether the write turned the secret.
  final bool _isTurned;

  /// Nothing to say: the first call, and after [SessionRefreshRevoke].
  const SessionRefreshAnswer.nothing() : this._(code: 0);

  /// The session is not in the table.
  const SessionRefreshAnswer.missing() : this._(code: 1);

  /// The row of the session: its [account], the digest of its current
  /// secret unless the row was read without it, when it last turned and
  /// when it ends.
  SessionRefreshAnswer.found({
    required String account,
    required String? refreshHash,
    required DateTime refreshedAt,
    required DateTime expiresAt,
  }) : this._(code: 2, text: account, hash: refreshHash, times: [refreshedAt, expiresAt]);

  /// The current [role] of the account, or null to refuse it.
  const SessionRefreshAnswer.role(String? role) : this._(code: 3, text: role);

  /// Whether the write turned the secret of exactly one row.
  const SessionRefreshAnswer.turned({required bool isTurned}) : this._(code: 4, isTurned: isTurned);

  const SessionRefreshAnswer._({
    required this._code,
    this._text,
    this._hash,
    this._times = const [],
    this._isTurned = false,
  });

  /// Writes this answer, as the kit reads it.
  void _write(KitWriter arguments) {
    arguments.u8(_code);
    switch (_code) {
      case 2:
        arguments
          ..text(_text!)
          ..optionalText(_hash);
        for (final time in _times) {
          arguments.i64(time.microsecondsSinceEpoch);
        }
      case 3:
        arguments.optionalText(_text);
      case 4:
        arguments.u8(_isTurned ? 1 : 0);
    }
  }
}

/// What the host does next for a [SessionRefresh].
sealed class SessionRefreshStep {
  /// A step of a refresh.
  const SessionRefreshStep();
}

/// Reads the session [id]; answer [SessionRefreshAnswer.missing] or
/// [SessionRefreshAnswer.found].
final class SessionRefreshFind extends SessionRefreshStep {
  /// The identifier of the session.
  final String id;

  /// Reads the session [id].
  const SessionRefreshFind(this.id);
}

/// Asks the current role of [account]; answer [SessionRefreshAnswer.role].
final class SessionRefreshRoleOf extends SessionRefreshStep {
  /// The account of the session.
  final String account;

  /// Asks the role of [account].
  const SessionRefreshRoleOf(this.account);
}

/// Writes the digest [nextHash] of the next secret, [refreshedAt] and
/// [expiresAt], only where the digest of the current secret is still
/// [hash]; answer [SessionRefreshAnswer.turned].
final class SessionRefreshTurn extends SessionRefreshStep {
  /// The digest of the current secret, which the write is conditioned on.
  final String hash;

  /// The digest of the next secret.
  final String nextHash;

  /// When the secret turns.
  final DateTime refreshedAt;

  /// When the session now ends.
  final DateTime expiresAt;

  /// Turns the secret whose digest is [hash].
  const SessionRefreshTurn({
    required this.hash,
    required this.nextHash,
    required this.refreshedAt,
    required this.expiresAt,
  });
}

/// Logs that an old secret of the session of [account] came back [turns]
/// turns behind, and revokes the session; answer
/// [SessionRefreshAnswer.nothing].
final class SessionRefreshRevoke extends SessionRefreshStep {
  /// The account of the session.
  final String account;

  /// How many turns behind the secret presented is.
  final int turns;

  /// Revokes the session of [account].
  const SessionRefreshRevoke({required this.account, required this.turns});
}

/// Issues the tokens of the session: the refresh is over.
final class SessionRefreshIssue extends SessionRefreshStep {
  /// The account of the session.
  final String account;

  /// Its current role.
  final String role;

  /// The refresh token to hand back: the session, a dot and the next
  /// secret.
  final String token;

  /// When the lifetime of the refresh token starts.
  final DateTime from;

  /// Whether the secret turned now, rather than a retry answered the same.
  final bool isTurned;

  /// Issues the tokens of the session of [account] of [role].
  const SessionRefreshIssue({
    required this.account,
    required this.role,
    required this.token,
    required this.from,
    required this.isTurned,
  });
}

/// Refuses the refresh token: the refresh is over.
final class SessionRefreshRefuse extends SessionRefreshStep {
  /// Refuses the token.
  const SessionRefreshRefuse();
}

/// The refresh of one token, step by step, in the kit.
///
/// Each [next] takes the answer to the last step and gives the next one,
/// until [SessionRefreshIssue] or [SessionRefreshRefuse]; [close] frees it
/// in the kit, which a collection of the object also does.
final class SessionRefresh {
  /// The handle of the refresh in the kit.
  final int _handle;

  /// Whether [close] ran.
  bool _isClosed = false;

  /// The refresh of the token [presented], whose secrets are chained under
  /// [key], at [now].
  factory SessionRefresh({required String presented, required List<int> key, required DateTime now}) =>
      SessionRefresh._(
        kitCall(
          op: _Op.open,
          write: (arguments) => arguments
            ..text(presented)
            ..bytes(key)
            ..i64(now.microsecondsSinceEpoch),
        ).u64(),
      );

  SessionRefresh._(this._handle) {
    kitHandles.attach(this, _handle, detach: this);
  }

  /// Takes [answer] to the last step and gives the next one.
  ///
  /// Throws a `KitFailure` when the answer is not one the last step asks
  /// for, or when the refresh is over, and a [StateError] once closed.
  SessionRefreshStep next(SessionRefreshAnswer answer) {
    if (_isClosed) throw StateError('The session refresh is closed.');
    final step = kitCall(
      op: _Op.next,
      write: (arguments) {
        arguments.u64(_handle);
        answer._write(arguments);
      },
    );
    return switch (step.u8()) {
      0 => SessionRefreshFind(step.text()),
      1 => SessionRefreshRoleOf(step.text()),
      2 => SessionRefreshTurn(
        hash: step.text(),
        nextHash: step.text(),
        refreshedAt: _time(step),
        expiresAt: _time(step),
      ),
      3 => SessionRefreshRevoke(account: step.text(), turns: step.u32()),
      4 => SessionRefreshIssue(
        account: step.text(),
        role: step.text(),
        token: step.text(),
        from: _time(step),
        isTurned: step.boolean(),
      ),
      _ => const SessionRefreshRefuse(),
    };
  }

  /// Frees the refresh in the kit; a second call does nothing.
  void close() {
    if (_isClosed) return;
    _isClosed = true;
    kitHandles.detach(this);
    kitRelease(_handle);
  }
}

/// The instant of the next `i64` of [step], in microseconds.
DateTime _time(KitReader step) => DateTime.fromMicrosecondsSinceEpoch(step.i64(), isUtc: true);

/// The sessions one instance knows are alive, in the kit, so that an
/// access token is checked against the session table once every
/// `sessions.check_lifetime_ms` per session instead of once per call.
///
/// A session revoked on another instance keeps its access tokens accepted
/// here until its entry is older than the check lifetime; a revocation on
/// this instance forgets it at once, or forgets every session ([all]) when
/// several were revoked. Once more than `sessions.max_alive` are held, the next
/// session found alive starts the cache over. The host reads the table;
/// the cache stays in the kit, released once this object is collected.
///
/// ```dart
/// final alive = SessionsAlive();
/// if (alive.check(id, now: now)) return true;
/// final session = await sessionTable.find(id);
/// return alive.settle(id, now: now, expiresAt: session?.expiresAt);
/// ```
final class SessionsAlive {
  /// The handle of the cache in the kit.
  final int _handle;

  /// An empty cache, with the lifetime and the ceiling of the policy table.
  SessionsAlive() : _handle = kitCall(op: _Op.aliveInitialize, write: (_) {}).u64() {
    kitHandles.attach(this, _handle);
  }

  /// Whether the session [id] was found alive less than the check lifetime
  /// before [now], so that no read is needed.
  bool check({required String id, required DateTime now}) => kitCall(
    op: _Op.aliveCheck,
    write: (arguments) => arguments
      ..u64(_handle)
      ..text(id)
      ..i64(now.microsecondsSinceEpoch),
  ).boolean();

  /// Takes what the read of the session [id] at [now] found: the end of its
  /// refresh token, or null when its row is gone. Answers whether the
  /// session is alive, which the cache then remembers.
  bool settle({required String id, required DateTime now, required DateTime? expiresAt}) => kitCall(
    op: _Op.aliveSettle,
    write: (arguments) {
      arguments
        ..u64(_handle)
        ..text(id)
        ..i64(now.microsecondsSinceEpoch)
        ..u8(expiresAt == null ? 0 : 1);
      if (expiresAt != null) arguments.i64(expiresAt.microsecondsSinceEpoch);
    },
  ).boolean();

  /// Records that the session [id] turned its refresh secret [at], which
  /// proves it alive then.
  void seen({required String id, required DateTime at}) => kitCall(
    op: _Op.aliveSeen,
    write: (arguments) => arguments
      ..u64(_handle)
      ..text(id)
      ..i64(at.microsecondsSinceEpoch),
  );

  /// Forgets the session [id], revoked on this instance.
  void forget(String id) => kitCall(
    op: _Op.aliveForget,
    write: (arguments) => arguments
      ..u64(_handle)
      ..optionalText(id),
  );

  /// Every session the cache holds, which [AliveSessions.forget] forgets
  /// when sessions the cache cannot name were revoked.
  ///
  /// ```dart
  /// alive.all.forget();
  /// ```
  AliveSessions get all => AliveSessions._(_handle);
}

/// Every session a [SessionsAlive] holds, which [SessionsAlive.all] gives.
final class AliveSessions {
  /// The handle of the cache in the kit.
  final int _handle;

  const AliveSessions._(this._handle);

  /// Forgets every session.
  void forget() => kitCall(
    op: _Op.aliveForget,
    write: (arguments) => arguments
      ..u64(_handle)
      ..optionalText(null),
  );
}

/// Whether a session proved its owner recently enough, at [now], for a
/// change a stolen session must not make: it is still open ([expiresAt])
/// and its owner proved who they are ([authenticatedAt]) at most
/// `sessions.recent_proof_ms` ago. A session not read, with neither time,
/// is not recent.
///
/// ```dart
/// final isRecent = isRecentSession(now: now, expiresAt: row.expiresAt, authenticatedAt: row.authenticatedAt);
/// ```
bool isRecentSession({required DateTime now, DateTime? expiresAt, DateTime? authenticatedAt}) => kitCall(
  op: _Op.recent,
  write: (arguments) {
    arguments.i64(now.microsecondsSinceEpoch);
    if (expiresAt == null || authenticatedAt == null) {
      arguments.u8(0);
    } else {
      arguments
        ..u8(1)
        ..i64(expiresAt.microsecondsSinceEpoch)
        ..i64(authenticatedAt.microsecondsSinceEpoch);
    }
  },
).boolean();

/// The first secret of a new session, drawn from the system by the kit.
@immutable
final class NewSessionSecret {
  /// The SHA-256 of the secret, in lower-case hexadecimal, for the row.
  final String hash;

  /// The refresh token for the client: the session, a dot and the secret.
  final String token;

  /// The secret whose digest is [hash], handed out as [token].
  const NewSessionSecret({required this.hash, required this.token});
}

/// The first secret of the new session [id]: 32 bytes of the system, the
/// digest to store and the refresh token to hand out.
///
/// ```dart
/// final secret = newSessionSecret(id);
/// // write secret.hash in the row, hand secret.token to the client
/// ```
NewSessionSecret newSessionSecret(String id) {
  final answer = kitCall(op: _Op.secretNew, write: (arguments) => arguments.text(id));
  return NewSessionSecret(hash: answer.text(), token: answer.text());
}
