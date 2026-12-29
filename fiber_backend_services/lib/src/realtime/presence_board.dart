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

/// The presences of the sockets of this instance, held in Valkey.
library;

import 'dart:async';

import 'package:fiber_backend_services/src/diagnostics/logging/logger.dart';
import 'package:fiber_backend_services/src/engine/services.dart'
    show PresenceBoardHandle, PresenceHost, PresenceLevel, PresenceLine, readPresenceHeard;
import 'package:fiber_backend_services/src/environment/policy.dart';
import 'package:fiber_backend_services/src/realtime/presence.dart';
import 'package:fiber_backend_services/src/realtime/transport/realtime_transport.dart';
import 'package:meta/meta.dart';

/// The logger of the presences, whose lines carry the scope `realtime`.
const Logger _log = Logger('realtime');

/// The presences the sockets of this instance hold, and the changes the
/// instances tell each other.
///
/// Each presence is one field of a hash of Valkey per topic, under the
/// reference of its socket, holding its key, its state and the moment it
/// lapses, [lease] ahead; this instance holds its own again every
/// [renewal], and the hash itself expires once nobody holds it. A socket
/// that closes removes its field and tells its departure. An instance that
/// stops without a word leaves fields that lapse: every instance whose
/// sockets are on the topic looks for them each [renewal], removes them,
/// and the one whose removal took tells their departure, so a ghost lasts
/// a minute at most and is told once.
///
/// The engine keeps the presences of this instance, renews them and
/// removes the lapsed ones, through the transport and the log this board
/// hands it; the field and the changes are written and read by the engine,
/// the same for every binding, so the instances of a fleet see each
/// other's presences, and a state is handed on as the JSON it was written
/// in.
///
/// The bus owns one, which `Subscription` reaches through it:
///
/// ```dart
/// final members = await board.join(presence, ref);
/// board.changes('room:7').listen(send);
/// await board.leave(presence, ref);
/// ```
@internal
final class PresenceBoard {
  /// The presences of this instance in the engine.
  final PresenceBoardHandle _board;

  /// The listeners of the changes of each topic.
  final Map<String, Set<StreamController<PresenceChange>>> _listeners = {};

  /// The timer that holds the presences again, while one is held.
  Timer? _renewing;

  PresenceBoard._(this._board);

  /// The board over [transport], ready.
  static Future<PresenceBoard> initialize(RealtimeTransport transport) async {
    final host = _Host(transport);
    return PresenceBoard._(await PresenceBoardHandle.initialize(host));
  }

  /// How long a presence lasts unless held again, forty-five seconds.
  static Duration get lease => Policy.duration('presence.lease_ms');

  /// How often this instance holds its presences again and looks for the
  /// lapsed ones, fifteen seconds.
  static Duration get renewal => Policy.duration('presence.renewal_ms');

  /// Holds [presence] for the socket [ref], tells its arrival, and answers
  /// who is on its topic now, this socket included, by reference.
  ///
  /// Throws a `Refusal.unavailable` when Valkey does not take it.
  Future<Map<String, PresenceJoin>> join({required Presence presence, required String ref}) async {
    final joined = _board.join(reference: ref, topic: presence.topic.id, key: presence.key, state: presence.state);
    _followHolding();
    final members = await joined;
    return {
      for (final member in members)
        member.reference: PresenceJoin(ref: member.reference, key: member.key, state: member.state),
    };
  }

  /// Replaces the state of the presence of [ref] by [state], encoded as
  /// JSON, and tells it; does nothing for a socket that holds none.
  Future<void> track({required String ref, required String state}) => _board.track(reference: ref, state: state);

  /// Removes the presence of [ref] and tells its departure; does nothing
  /// for a socket that holds none.
  Future<void> leave(String ref) {
    final left = _board.leave(reference: ref);
    _followHolding();
    return left;
  }

  /// The changes of who is on [topicId] from now on, until the stream is
  /// cancelled.
  Stream<PresenceChange> changes(String topicId) {
    late final StreamController<PresenceChange> controller;
    controller = StreamController(
      onListen: () => _listeners.putIfAbsent(topicId, () => {}).add(controller),
      onCancel: () {
        final listeners = _listeners[topicId];
        listeners?.remove(controller);
        if (listeners != null && listeners.isEmpty) _listeners.remove(topicId);
      },
    );
    return controller.stream;
  }

  /// Hands the change [payload] that arrived on [topicId] to its
  /// listeners, once it reads as a change of presence; drops and logs one
  /// that does not, which only whoever can publish on Valkey could send.
  void received({required String topicId, required String payload}) {
    final listeners = _listeners[topicId];
    if (listeners == null) return;
    final heard = readPresenceHeard(payload);
    if (heard == null) {
      _log.warning(
        message: 'presence dropped, it is not a change of presence',
        fields: {'topic': topicId},
      );
      return;
    }
    final state = heard.state;
    final change = state == null
        ? PresenceLeave(ref: heard.reference, key: heard.key)
        : PresenceJoin(ref: heard.reference, key: heard.key, state: state);
    for (final controller in [...listeners]) {
      controller.add(change);
    }
  }

  /// Stops holding the presences of this instance again; those still held
  /// lapse within [lease].
  void dispose() {
    _renewing?.cancel();
    _renewing = null;
    _board.dispose();
  }

  /// Holds again every presence of this instance and removes the lapsed
  /// ones, as the timer does every [renewal]; waits for the renewal under
  /// way when one is, rather than starting a second.
  ///
  /// An instance whose sockets are on many topics may take longer than
  /// [renewal] to renew them, and a timer that started a renewal on every
  /// tick would then run them side by side, each adding its round trips
  /// to Valkey while the one before it is still at work.
  @visibleForTesting
  Future<void> renewNow() => _board.renew();

  /// Runs the timer of the renewals while the engine holds a presence of
  /// this instance, and stops it once it holds none.
  void _followHolding() {
    final holding = _board.holding();
    if (!holding.isHolding) {
      _renewing?.cancel();
      _renewing = null;
      return;
    }
    _renewing ??= Timer.periodic(holding.renewal, (_) => unawaited(renewNow()));
  }
}

/// The transport and the log of a board, as the engine asks them.
final class _Host implements PresenceHost {
  /// Where presences are held and changes go.
  final RealtimeTransport _transport;

  /// The host over [_transport].
  _Host(this._transport);

  @override
  Future<void> hold({required String topic, required Map<String, String> fields, required Duration keep}) =>
      _transport.holdPresence(topicId: topic, entries: fields, keep: keep);

  @override
  Future<Map<String, String>> presenceOn(String topic) => _transport.presenceOn(topic);

  @override
  Future<bool> drop({required String topic, required String reference}) =>
      _transport.dropPresence(topicId: topic, ref: reference);

  @override
  Future<void> publish({required String topic, required String payload}) =>
      _transport.publishPresence(topicId: topic, payload: payload);

  @override
  void log(PresenceLine line) {
    final logger = Logger(line.scope);
    switch (line.level) {
      case PresenceLevel.info:
        logger.info(message: line.message, fields: line.fields);
      case PresenceLevel.warning:
        logger.warning(message: line.message, fields: line.fields);
      case PresenceLevel.error:
        logger.error(message: line.message, fields: line.fields);
    }
  }
}
