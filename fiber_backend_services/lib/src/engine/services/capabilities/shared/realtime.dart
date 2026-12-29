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

/// The operations of `engine_services` this file calls.
abstract final class _Op {
  /// `REALTIME_PATTERN`.
  static const int pattern = 0x1060;

  /// `REALTIME_READ`.
  static const int read = 0x1061;

  /// `REALTIME_PUBLISH`.
  static const int publish = 0x1062;

  /// `REALTIME_PUBLISH_KEPT`.
  static const int publishKept = 0x1063;

  /// `REALTIME_KEPT_AFTER`.
  static const int keptAfter = 0x1064;

  /// `REALTIME_MARK_GAP`.
  static const int markGap = 0x1065;

  /// `PRESENCE_PUBLISH`.
  static const int publishPresence = 0x1066;

  /// `PRESENCE_HOLD`.
  static const int holdPresence = 0x1067;

  /// `PRESENCE_ON`.
  static const int presenceOn = 0x1068;

  /// `PRESENCE_DROP`.
  static const int dropPresence = 0x1069;
}

/// A message heard on a channel of the bus: the topic it is on, its
/// payload, the place of a kept event in the stream of its family, null
/// for another message, and whether it is a change of presence.
///
/// ```dart
/// final heard = realtime.read(channel, payload);
/// if (heard != null && !heard.isPresence) deliver(heard.topic, heard.payload);
/// ```
final class ValkeyRealtimeHeard {
  /// The topic the message is on.
  final String topic;

  /// The payload of the message.
  final String payload;

  /// The place of a kept event in the stream of its family, or null.
  final String? id;

  /// Whether the message is a change of presence.
  final bool isPresence;

  /// The message [payload] on [topic], kept at [id], a change of presence
  /// when [isPresence].
  const ValkeyRealtimeHeard({required this.topic, required this.payload, this.id, this.isPresence = false});
}

/// An event a replay gives back: its place, its topic and its payload.
///
/// ```dart
/// final replay = await realtime.keptAfter(family: 'todos', after: '1-0', limit: 100);
/// replay.events.first.data; // {"done":true}
/// ```
final class ValkeyKeptEvent {
  /// The place of the event in the stream of its family.
  final String id;

  /// The topic of the event.
  final String topic;

  /// The payload of the event.
  final String data;

  /// The event at [id] on [topic] with [data].
  const ValkeyKeptEvent({required this.id, required this.topic, required this.data});
}

/// The events a replay gives back and whether nothing was lost between
/// the place asked and the last of them.
///
/// ```dart
/// final replay = await realtime.keptAfter(family: 'todos', after: '1-0', limit: 100);
/// if (!replay.isComplete) resync();
/// ```
final class ValkeyReplay {
  /// The events, in their order in the stream.
  final List<ValkeyKeptEvent> events;

  /// Whether nothing was lost between the place asked and the last event.
  final bool isComplete;

  /// The [events] of a replay, complete when [isComplete].
  const ValkeyReplay({required this.events, required this.isComplete});
}

/// What the realtime bus writes in the Valkey of [client], each step one
/// call of the services: the channels its events and presences travel on,
/// the streams that keep the events of a family, and the hashes of the
/// presences.
///
/// Every name starts with `<prefix>scribe:realtime:<database>:`, from the
/// address of [client], so two projects that share a server never hear
/// each other. The services write the same names and entries for every
/// binding, so any instance hears and replays what another instance
/// published. The host keeps the subscription to [pattern] and
/// hands each message it hears to [read].
///
/// Each method that waits throws a [ValkeyCommandFailure] when Valkey
/// refuses the command, a [ValkeyUnavailable] when Valkey cannot be
/// reached, and a [StateError] once the client is closed.
///
/// ```dart
/// final realtime = ValkeyRealtime(client);
/// final id = await realtime.publishKept(topic: 'todo:7', payload: '{}', family: 'todo', keep: 1000);
/// final replay = await realtime.keptAfter(family: 'todo', after: id, limit: 100);
/// ```
final class ValkeyRealtime {
  /// The client the commands go through.
  final ValkeyClient client;

  /// The pattern an instance subscribes to, every channel of the bus,
  /// `<prefix>scribe:realtime:<database>:*`.
  final String pattern;

  /// The bus in the Valkey of [client].
  ValkeyRealtime(this.client)
    : pattern = kitCall(
        op: _Op.pattern,
        write: (arguments) => arguments
          ..text(client.url.prefix)
          ..u32(client.url.database),
      ).text();

  /// What [payload], heard on [channel], reads as, or null for a message
  /// to drop: on a channel outside the bus, or a kept event whose place is
  /// not one Valkey writes, which only whoever can publish could send.
  ValkeyRealtimeHeard? read(String channel, String payload) {
    final answer = kitCall(
      op: _Op.read,
      write: (arguments) => arguments
        ..text(client.url.prefix)
        ..u32(client.url.database)
        ..text(channel)
        ..text(payload),
    );
    return switch (answer.u8()) {
      1 => ValkeyRealtimeHeard(topic: answer.text(), payload: answer.text()),
      2 => ValkeyRealtimeHeard(topic: answer.text(), payload: answer.text(), id: answer.text()),
      3 => ValkeyRealtimeHeard(topic: answer.text(), payload: answer.text(), isPresence: true),
      _ => null,
    };
  }

  /// Publishes the event [payload] of [topic], which no family keeps.
  Future<void> publish({required String topic, required String payload}) => _call(
    op: _Op.publish,
    write: (arguments) => arguments
      ..text(topic)
      ..text(payload),
    read: (_) {},
  );

  /// Keeps the event [payload] of [topic] in the stream of [family], near
  /// [keep] entries, publishes it with its place, and answers the place.
  ///
  /// Keeping and publishing run as one script, so no instance receives an
  /// event a replay would not find. Throws a [ValkeyCommandFailure] when
  /// Valkey answers something else than a place.
  Future<String> publishKept({
    required String topic,
    required String payload,
    required String family,
    required int keep,
  }) => _call(
    op: _Op.publishKept,
    write: (arguments) => arguments
      ..text(family)
      ..u64(keep)
      ..text(topic)
      ..text(payload),
    read: (answer) => answer.text(),
  );

  /// The events of [family] after the place [after], at most [limit], and
  /// whether nothing was lost between [after] and the last of them.
  ///
  /// The replay is incomplete once the stream dropped what followed
  /// [after], met a gap or an entry it cannot read, holds more than
  /// [limit], or Valkey refused the reading, as it does for a family that
  /// kept nothing yet; only an unreachable Valkey or a closed client
  /// throws.
  Future<ValkeyReplay> keptAfter({
    required String family,
    required String after,
    required int limit,
  }) => _call(
    op: _Op.keptAfter,
    write: (arguments) => arguments
      ..text(family)
      ..text(after)
      ..u32(limit),
    read: (answer) {
      final isComplete = answer.boolean();
      final events = [
        for (var index = answer.u32(); index > 0; index--)
          ValkeyKeptEvent(id: answer.text(), topic: answer.text(), data: answer.text()),
      ];
      return ValkeyReplay(events: events, isComplete: isComplete);
    },
  );

  /// Marks a gap in the stream of [family], near [keep] entries, which no
  /// replay reads past.
  Future<void> markGap({required String family, required int keep}) => _call(
    op: _Op.markGap,
    write: (arguments) => arguments
      ..text(family)
      ..u64(keep),
    read: (_) {},
  );

  /// Publishes the change of presence [payload] on [topic].
  Future<void> publishPresence({required String topic, required String payload}) => _call(
    op: _Op.publishPresence,
    write: (arguments) => arguments
      ..text(topic)
      ..text(payload),
    read: (_) {},
  );

  /// Writes [entries], from the reference of each socket to its field, on
  /// [topic], and keeps the hash [keep] from now; does nothing for no
  /// entry.
  Future<void> holdPresence({
    required String topic,
    required Map<String, String> entries,
    required Duration keep,
  }) async {
    if (entries.isEmpty) return;
    await _call(
      op: _Op.holdPresence,
      write: (arguments) {
        arguments
          ..text(topic)
          ..u64(keep.inMilliseconds)
          ..u32(entries.length);
        for (final MapEntry(key: ref, :value) in entries.entries) {
          arguments
            ..text(ref)
            ..text(value);
        }
      },
      read: (_) {},
    );
  }

  /// Every field held on [topic], by the reference of its socket, in the
  /// order Valkey gives them.
  Future<Map<String, String>> presenceOn(String topic) => _call(
    op: _Op.presenceOn,
    write: (arguments) => arguments.text(topic),
    read: (answer) => {
      for (var index = answer.u32(); index > 0; index--) answer.text(): answer.text(),
    },
  );

  /// Whether the field of [ref] was on [topic] and this call removed it.
  Future<bool> dropPresence({required String topic, required String ref}) => _call(
    op: _Op.dropPresence,
    write: (arguments) => arguments
      ..text(topic)
      ..text(ref),
    read: (answer) => answer.boolean(),
  );

  /// The value [read] reads from the answer of [op], the client, the
  /// prefix and the database first, then what [write] writes.
  Future<T> _call<T>({
    required int op,
    required void Function(KitWriter arguments) write,
    required T Function(KitReader answer) read,
  }) async {
    final answer = await ServiceMailbox.call(op, (arguments) {
      arguments
        ..u64(client.handle)
        ..text(client.url.prefix)
        ..u32(client.url.database);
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
