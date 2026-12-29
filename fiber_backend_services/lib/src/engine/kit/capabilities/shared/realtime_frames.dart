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

/// The operations of `engine_kit::op` this file calls.
abstract final class _Op {
  /// `FRAME_OPEN`.
  static const int open = 0x1810;

  /// `FRAME_EVENT`.
  static const int event = 0x1811;

  /// `FRAME_REPLY`.
  static const int reply = 0x1812;

  /// `FRAME_PRESENCE_STATE`.
  static const int presenceState = 0x1813;

  /// `FRAME_PRESENCE_JOIN`.
  static const int presenceJoin = 0x1814;

  /// `FRAME_PRESENCE_LEAVE`.
  static const int presenceLeave = 0x1815;

  /// `FRAME_GAP`.
  static const int gap = 0x1816;

  /// `FRAME_ERROR`.
  static const int error = 0x1817;

  /// `FRAME_READ_TRACK`.
  static const int readTrack = 0x1818;

  /// `FRAME_READ_SINCE`.
  static const int readSince = 0x1819;

  /// `PLACE_CHECK`.
  static const int placeCheck = 0x1820;

  /// `PLACE_COMPARE`.
  static const int placeCompare = 0x1821;
}

/// A presence a `presence` frame lists: the reference of its socket, whose
/// presence it is, and its state as JSON.
///
/// ```dart
/// presenceJoinFrame(topic: 'room:1', member: const FramedPresence(ref: 'r1', key: 'ana', state: 'null'));
/// ```
final class FramedPresence {
  /// The reference of the socket.
  final String ref;

  /// Whose presence it is.
  final String key;

  /// Its state as JSON.
  final String state;

  /// The presence of [key] with [state], held by the socket [ref].
  const FramedPresence({required this.ref, required this.key, required this.state});
}

/// The `open` frame, the first of every socket, sent once its topics are
/// followed, `{"type":"open"}`.
///
/// The frames of the realtime protocol are written and read by
/// `engine-kit` the same for every language, so the SDKs meet one protocol
/// whatever the language of the server. A value the host encoded, the data
/// of an event or a reply and the state of a presence, is written as
/// given; the host keeps its bounds, the size of a state and the number of
/// topics.
///
/// ```dart
/// startFrame(); // {"type":"open"}
/// replyFrame('42'); // {"type":"reply","data":42}
/// readTrackFrame('{"type":"track","state":1}'); // 1
/// ```
String startFrame() => kitCall(op: _Op.open, write: (_) {}).text();

/// The `event` frame of [data], the JSON of an event published on
/// [topic], with [id], its place, for an event its family keeps.
String eventFrame({required String topic, required String data, String? id}) => kitCall(
  op: _Op.event,
  write: (arguments) => arguments
    ..text(topic)
    ..text(data)
    ..optionalText(id),
).text();

/// The `reply` frame of [data], the JSON of what the route returned.
String replyFrame(String data) => kitCall(op: _Op.reply, write: (arguments) => arguments.text(data)).text();

/// The `presence` frame that lists [members] on [topic] by key, each key
/// in the order of its first member.
String presenceStateFrame({required String topic, required List<FramedPresence> members}) => kitCall(
  op: _Op.presenceState,
  write: (arguments) {
    arguments
      ..text(topic)
      ..u32(members.length);
    for (final member in members) {
      arguments
        ..text(member.ref)
        ..text(member.key)
        ..text(member.state);
    }
  },
).text();

/// The `presence` frame that tells the arrival of [member] on [topic].
String presenceJoinFrame({required String topic, required FramedPresence member}) => kitCall(
  op: _Op.presenceJoin,
  write: (arguments) => arguments
    ..text(topic)
    ..text(member.ref)
    ..text(member.key)
    ..text(member.state),
).text();

/// The `presence` frame that tells the socket [ref] left the presence of
/// [key] on [topic], without its state.
String presenceLeaveFrame({required String topic, required String ref, required String key}) => kitCall(
  op: _Op.presenceLeave,
  write: (arguments) => arguments
    ..text(topic)
    ..text(ref)
    ..text(key),
).text();

/// The `gap` frame of [family], whose events since the last one the
/// client received could not all be replayed.
String gapFrame(String family) => kitCall(op: _Op.gap, write: (arguments) => arguments.text(family)).text();

/// The `error` frame of a refusal of [kind] saying [message], about
/// [field] when given.
String errorFrame({required String kind, required String message, String? field}) => kitCall(
  op: _Op.error,
  write: (arguments) => arguments
    ..text(kind)
    ..text(message)
    ..optionalText(field),
).text();

/// The state a `track` frame of the client carries, the JSON as the
/// client wrote it, or null when [message] is not one: it starts with
/// `{"type":"track"` and is an object of exactly a `type`, `track`, and a
/// `state`.
String? readTrackFrame(String message) {
  final answer = kitCall(
    op: _Op.readTrack,
    write: (arguments) => arguments.text(message),
  );
  return answer.optionalText();
}

/// The places the `since` of an opening gives, by family, from
/// `todos:1729150000000-0,chat:...`: at most [limit] pairs are read, and
/// a pair whose family or place is not of its form is left out.
Map<String, String> readSince({required String text, required int limit}) {
  final answer = kitCall(
    op: _Op.readSince,
    write: (arguments) => arguments
      ..text(text)
      ..u32(limit),
  );
  return {
    for (var index = answer.u32(); index > 0; index--) answer.text(): answer.text(),
  };
}

/// Whether [text] is a place Valkey writes for a kept event,
/// `<milliseconds>-<rank>`, each of one to twenty digits.
///
/// ```dart
/// isRealtimePlace('1729150000000-0'); // true
/// isRealtimePlace('1729150000000'); // false
/// ```
bool isRealtimePlace(String text) => kitCall(op: _Op.placeCheck, write: (arguments) => arguments.text(text)).boolean();

/// The order of the places [a] and [b] of two kept events, by their
/// millisecond then their rank: negative, zero or positive, as
/// [Comparable.compare].
///
/// Throws a [FormatException] when either is not a place.
///
/// ```dart
/// compareRealtimePlaces('5-1', '5-0'); // 1
/// ```
int compareRealtimePlaces(String a, String b) {
  final order = kitCall(
    op: _Op.placeCompare,
    write: (arguments) => arguments
      ..text(a)
      ..text(b),
  ).u8();
  if (order == 3) throw FormatException('Not two places of Valkey.', '$a $b');
  return order - 1;
}
