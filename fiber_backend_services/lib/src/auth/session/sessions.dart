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

import 'package:fiber_backend_services/src/auth/session/token/access_token.dart';
import 'package:fiber_backend_services/src/auth/session/token/session_keys.dart';
import 'package:fiber_backend_services/src/auth/session/token/session_tokens.dart';
import 'package:fiber_backend_services/src/auth/tables/gen/database.dart';
import 'package:fiber_backend_services/src/database/table/write/write_result.dart';
import 'package:fiber_backend_services/src/diagnostics/logging/logger.dart';
import 'package:fiber_backend_services/src/engine/kit.dart' as kit;
import 'package:fiber_backend_services/src/environment/policy.dart';
import 'package:fiber_backend_services/src/types/scope/request_scope.dart';
import 'package:fiber_backend_services/src/types/values/clock.dart';
import 'package:fiber_backend_services/src/types/values/identifier.dart';

/// The journal of `auth`, which names a session closed because one of its
/// old refresh tokens came back.
const Logger _log = Logger('auth');

/// The open sessions: issued at sign-in, refreshed, listed, revoked.
///
/// `AuthCapability.initialize` builds one for the server, and every flow that
/// opens a session goes through it.
///
/// A session has two tokens. The access token is short, fifteen minutes,
/// and checked without the database. The refresh token is long, thirty days
/// renewed at each use, and only its SHA-256 is stored; it reads
/// `<session>.<secret>`.
///
/// **Each refresh turns the secret**, and the next secret is derived from
/// the current one with HMAC under a key of the session secret, rather than
/// drawn at random, so the secrets of a session form a chain. A client that
/// retries a refresh whose answer it lost presents the previous secret
/// again: within [retryGrace], the same next secret is derived and
/// answered, without storing it anywhere. Any older secret of the chain
/// that comes back, up to [reuseDepth] turns old, means that two parties
/// hold the session, one of them a thief, and the whole session is
/// revoked. Following the chain forward is what proves the secret is an
/// old one of this session: a made-up secret leads nowhere, so knowing a
/// session identifier is not enough to close someone's session.
///
/// ```dart
/// final sessions = Sessions(SessionKeys(current: settings.sessionSecret));
/// final tokens = await sessions.start(accountId: account.id, role: 'user');
/// await sessions.refresh(tokens.refreshToken, (id) async => 'user');
/// ```
final class Sessions {
  /// The keys that sign access tokens and chain refresh secrets.
  final SessionKeys keys;

  /// The sessions this instance found alive, kept by the kit, which starts
  /// over once it holds more than `sessions.max_alive` of them.
  final kit.SessionsAlive _alive = kit.SessionsAlive();

  /// Sessions signed and chained with [keys].
  Sessions(this.keys);

  /// How long an access token is accepted.
  static Duration get accessLifetime => Policy.duration('sessions.access_lifetime_ms');

  /// How long a refresh token is accepted after its last use.
  static Duration get refreshLifetime => Policy.duration('sessions.refresh_lifetime_ms');

  /// How long after a refresh the previous secret still answers the same.
  static Duration get retryGrace => Policy.duration('sessions.retry_grace_ms');

  /// How many turns back an old refresh secret is still recognised as one
  /// of its session, and revokes it.
  ///
  /// A client refreshes every quarter of an hour of use, so sixty-four
  /// turns cover two days of continuous use; following them costs
  /// sixty-four HMACs, a few tens of microseconds.
  static int get reuseDepth => Policy.count('sessions.reuse_depth');

  /// How long this instance trusts that a session it checked still exists.
  ///
  /// It bounds the delay between a revocation and the moment this instance
  /// refuses the session's access tokens, in exchange for one query per
  /// session every ten seconds instead of one per call.
  static Duration get checkLifetime => Policy.duration('sessions.check_lifetime_ms');

  /// The most sessions [of] answers for one account.
  static int get listed => Policy.count('sessions.listed');

  /// How long after its owner last proved who they are a session may make
  /// a sensitive change, such as replacing the email or deleting the
  /// account.
  ///
  /// A session lives for weeks on a phone left unlocked on a table; a
  /// change that hands the account to someone else asks for a proof of the
  /// last minutes, a sign-in or a reauthentication.
  static Duration get recentProof => Policy.duration('sessions.recent_proof_ms');

  /// Opens a session for [accountId] of [role], on [deviceId] when known.
  ///
  /// [deviceToken] is handed back in the tokens, for the client to keep.
  /// The session records the address and the user agent of the request in
  /// progress, and the time of the sign-in as its last proof. Inside the
  /// transaction of a sign-up, it disappears with the account if the
  /// sign-up fails. Throws a [StateError] when the row cannot be written.
  Future<SessionTokens> start({
    required AccountId accountId,
    required String role,
    DeviceId? deviceId,
    String? deviceToken,
  }) async {
    final id = SessionId(Identifier.next());
    final secret = kit.newSessionSecret(id);
    final now = Clock.now();
    final scope = RequestScope.current;
    final inserted = await sessionTable.insert(
      SessionDraft(
        id: id,
        accountId: accountId,
        deviceId: deviceId,
        refreshHash: secret.hash,
        createdAt: now,
        authenticatedAt: now,
        refreshedAt: now,
        expiresAt: now.add(refreshLifetime),
        ip: scope?.ip,
        userAgent: scope?.userAgent,
      ),
    );
    if (inserted case Rejected(:final refusal)) {
      throw StateError('A session could not be written: ${refusal.message}');
    }
    return _tokens(
      accountId: accountId,
      role: role,
      id: id,
      refreshToken: secret.token,
      from: now,
      deviceToken: deviceToken,
    );
  }

  /// New tokens for the refresh token [presented], or null when it opens
  /// nothing.
  ///
  /// [roleOf] gives the current role of the account, or null to refuse it,
  /// so that a token never carries a role the account no longer has. Two
  /// refreshes at once are settled by an update conditioned on the current
  /// hash: one turns the secret, the other is answered as a retry. An old
  /// secret of the session revokes it, as the class says. The kit of the
  /// engine judges each step; this method reads and writes the table.
  ///
  /// A token whose session part is not an identifier scribe writes answers
  /// null before any query, as a token that names no session, rather than
  /// reaching Postgres, which refuses such a text as a `uuid`:
  ///
  /// ```dart
  /// await sessions.refresh('0199.secret', roleOf); // null
  /// ```
  Future<SessionTokens?> refresh({
    required String presented,
    required Future<String?> Function(AccountId accountId) roleOf,
  }) async {
    final refresh = kit.SessionRefresh(presented: presented, key: keys.refresh, now: Clock.now());
    try {
      var answer = const kit.SessionRefreshAnswer.nothing();
      var id = const SessionId('');
      while (true) {
        switch (refresh.next(answer)) {
          case kit.SessionRefreshFind(id: final read):
            id = SessionId(read);
            final session = await sessionTable.key(id).get();
            answer = session == null
                ? const kit.SessionRefreshAnswer.missing()
                : kit.SessionRefreshAnswer.found(
                    account: session.accountId,
                    refreshHash: session.refreshHash,
                    refreshedAt: session.refreshedAt,
                    expiresAt: session.expiresAt,
                  );
          case kit.SessionRefreshRoleOf(:final account):
            answer = kit.SessionRefreshAnswer.role(await roleOf(AccountId(account)));
          case kit.SessionRefreshTurn(:final hash, :final nextHash, :final refreshedAt, :final expiresAt):
            final turned = await sessionTable
                .where((o) => o.id.eq(id)..refreshHash.eq(hash))
                .update(
                  (o) => o.refreshHash(nextHash)
                    ..refreshedAt(refreshedAt)
                    ..expiresAt(expiresAt),
                );
            answer = kit.SessionRefreshAnswer.turned(
              isTurned: switch (turned) {
                Written(value: 1) => true,
                _ => false,
              },
            );
          case kit.SessionRefreshRevoke(:final account, :final turns):
            _log.warning(
              message: 'refresh token reused, session revoked',
              fields: {'account': account, 'turns': turns},
            );
            await revoke(id);
            answer = const kit.SessionRefreshAnswer.nothing();
          case kit.SessionRefreshIssue(:final account, :final role, :final token, :final from, :final isTurned):
            if (isTurned) _alive.seen(id: id, at: from);
            return _tokens(
              accountId: AccountId(account),
              role: role,
              id: id,
              refreshToken: token,
              from: from,
              deviceToken: null,
            );
          case kit.SessionRefreshRefuse():
            return null;
        }
      }
    } finally {
      refresh.close();
    }
  }

  /// The sessions of [accountId], the most recently refreshed first,
  /// [listed] at most.
  Future<List<Session>> of(AccountId accountId) => sessionTable
      .where((o) => o.accountId.eq(accountId))
      .order((o) => o.refreshedAt, isDescending: true)
      .limit(listed)
      .get();

  /// Whether the session [id] of [accountId] is open and its owner proved
  /// who they are on it within [recentProof].
  Future<bool> isRecent({required SessionId id, required AccountId accountId}) async {
    final session = await sessionTable.where((o) => o.id.eq(id)..accountId.eq(accountId)).one();
    return kit.isRecentSession(
      now: Clock.now(),
      expiresAt: session?.expiresAt,
      authenticatedAt: session?.authenticatedAt,
    );
  }

  /// Records that the owner of the session [id] proved who they are now.
  Future<void> reauthenticated(SessionId id) async =>
      sessionTable.where((o) => o.id.eq(id)).update((o) => o.authenticatedAt(Clock.now()));

  /// Removes the session [id]; its access tokens stop being accepted within
  /// [checkLifetime] on every instance.
  ///
  /// An [id] that is not an identifier scribe writes, such as one a client
  /// sent to `AuthCapability.signOut`, names no session and removes
  /// nothing, without a query.
  Future<void> revoke(SessionId id) async {
    if (!Identifier.isValid(id)) return;
    _alive.forget(id);
    await sessionTable.where((o) => o.id.eq(id)).delete();
  }

  /// Removes the session [id] when it belongs to [accountId], and answers
  /// whether it did.
  ///
  /// An [id] that is not an identifier scribe writes, such as one a route
  /// read from its request, answers false without a query.
  Future<bool> revokeOf({required AccountId accountId, required SessionId id}) async {
    if (!Identifier.isValid(id)) return false;
    _alive.forget(id);
    return switch (await sessionTable.where((o) => o.id.eq(id)..accountId.eq(accountId)).delete()) {
      Written(:final value) => value > 0,
      Rejected() => false,
    };
  }

  /// The sessions of [accountId], which [AccountSessions.revoke] removes.
  AccountSessions account(AccountId accountId) => AccountSessions._(sessions: this, accountId: accountId);

  /// Removes every session of [accountId], but [keep] when given, for
  /// [AccountSessions.revoke].
  Future<void> _revoke({required AccountId accountId, SessionId? keep}) async {
    _alive.all.forget();
    await sessionTable.where((o) {
      o.accountId.eq(accountId);
      if (keep != null) o.id.neq(keep);
      return o;
    }).delete();
  }

  /// Removes the sessions of [accountId] opened on [deviceId].
  ///
  /// Only the sessions of [accountId] go: a device identifier sent by a
  /// client, which names another account's device, closes nothing of that
  /// account. Identifiers that are not ones scribe writes remove nothing,
  /// without a query.
  Future<void> revokeDevice({required AccountId accountId, required DeviceId deviceId}) async {
    if (!Identifier.isValid(accountId) || !Identifier.isValid(deviceId)) return;
    _alive.all.forget();
    await sessionTable.where((o) => o.accountId.eq(accountId)..deviceId.eq(deviceId)).delete();
  }

  /// The access token [text] proves, when one of [keys] signed it and it
  /// has not expired, or null.
  AccessToken? verify(String text) => AccessToken.verify(text: text, keys: keys);

  /// Whether the session [id] still exists, checked at most once every
  /// [checkLifetime] on this instance.
  Future<bool> isAlive(SessionId id) async {
    final now = Clock.now();
    if (_alive.check(id: id, now: now)) return true;
    final session = await sessionTable.key(id).get();
    return _alive.settle(id: id, now: now, expiresAt: session?.expiresAt);
  }

  /// Removes the sessions whose refresh token has expired, and answers how
  /// many.
  Future<int> sweep() async => switch (await sessionTable.where((o) => o.expiresAt.lt(Clock.now())).delete()) {
    Written(:final value) => value,
    Rejected() => 0,
  };

  /// The tokens of session [id] with [refreshToken], whose refresh
  /// lifetime counts [from] its last turn.
  SessionTokens _tokens({
    required AccountId accountId,
    required String role,
    required SessionId id,
    required String refreshToken,
    required DateTime from,
    required String? deviceToken,
  }) {
    final accessExpiresAt = DateTime.fromMillisecondsSinceEpoch(
      (Clock.now().add(accessLifetime).millisecondsSinceEpoch ~/ 1000) * 1000,
      isUtc: true,
    );
    return SessionTokens(
      accountId: accountId,
      sessionId: id,
      accessToken: AccessToken(
        accountId: accountId,
        role: role,
        sessionId: id,
        expiresAt: accessExpiresAt,
      ).sign(keys.signing),
      accessExpiresAt: accessExpiresAt,
      refreshToken: refreshToken,
      refreshExpiresAt: from.add(refreshLifetime),
      deviceToken: deviceToken,
    );
  }
}

/// The sessions of one account, as [Sessions.account] selects them.
final class AccountSessions {
  /// The sessions of every account.
  final Sessions _sessions;

  /// The account the sessions belong to.
  final AccountId _accountId;

  /// The sessions of `accountId` among `sessions`.
  const AccountSessions._({required this._sessions, required this._accountId});

  /// Removes every session of the account, but [keep] when given.
  ///
  /// ```dart
  /// await sessions.account(accountId).revoke(keep: current);
  /// ```
  Future<void> revoke({SessionId? keep}) => _sessions._revoke(accountId: _accountId, keep: keep);
}
