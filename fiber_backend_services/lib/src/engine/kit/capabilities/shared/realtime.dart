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
  /// `PRESENCE_FIELD`.
  static const int field = 0x1801;

  /// `PRESENCE_JOIN`.
  static const int join = 0x1802;

  /// `PRESENCE_LEAVE`.
  static const int leave = 0x1803;

  /// `PRESENCE_READ_FIELD`.
  static const int readField = 0x1804;

  /// `PRESENCE_READ_CHANGE`.
  static const int readChange = 0x1805;
}

/// A presence as its field in the hash of its topic reads: whose it is,
/// its state as JSON, and when it lapses, in milliseconds since 1970.
///
/// ```dart
/// final field = readPresenceField('{"key":"ana","state":1,"until":5}');
/// field?.until; // 5
/// ```
final class PresenceField {
  /// Whose presence it is.
  final String key;

  /// Its state, the JSON as it was written.
  final String state;

  /// When it lapses, in milliseconds since 1970.
  final int until;

  /// The presence of [key] with [state] until [until].
  const PresenceField({required this.key, required this.state, required this.until});
}

/// A change of presence as it reads: the reference of the socket, whose
/// presence it is, and the state of an arrival as JSON, null for a
/// departure.
///
/// ```dart
/// final told = readPresenceChange('{"leave":{"ref":"r1","key":"ana"}}');
/// told?.state; // null, a departure
/// ```
final class PresenceTold {
  /// The reference of the socket.
  final String ref;

  /// Whose presence it is.
  final String key;

  /// The state of an arrival as JSON, or null for a departure.
  final String? state;

  /// The change of the presence of [key] held by the socket [ref], with
  /// [state] for an arrival.
  const PresenceTold({required this.ref, required this.key, required this.state});
}

/// The field the presence of [key] with [state], the JSON of its state,
/// holds in the hash of its topic until [until], in milliseconds since
/// 1970.
///
/// The kit writes it the same for every language, so an instance reads the
/// presences another instance holds. A state is
/// written as given, never encoded again.
///
/// ```dart
/// presenceField(key: 'ana', state: '{"name":"Ana"}', until: 1761000000000);
/// // {"key":"ana","state":{"name":"Ana"},"until":1761000000000}
/// ```
String presenceField({required String key, required String state, required int until}) => kitCall(
  op: _Op.field,
  write: (arguments) => arguments
    ..text(key)
    ..text(state)
    ..i64(until),
).text();

/// The change that tells the socket [ref] holds the presence of [key] with
/// [state], the JSON of its state.
///
/// ```dart
/// presenceJoin(ref: 'r1', key: 'ana', state: 'null'); // {"join":{"ref":"r1","key":"ana","state":null}}
/// ```
String presenceJoin({required String ref, required String key, required String state}) => kitCall(
  op: _Op.join,
  write: (arguments) => arguments
    ..text(ref)
    ..text(key)
    ..text(state),
).text();

/// The change that tells the socket [ref] left the presence of [key].
///
/// ```dart
/// presenceLeave(ref: 'r1', key: 'ana'); // {"leave":{"ref":"r1","key":"ana"}}
/// ```
String presenceLeave({required String ref, required String key}) => kitCall(
  op: _Op.leave,
  write: (arguments) => arguments
    ..text(ref)
    ..text(key),
).text();

/// The presence [field] holds, or null when it is not an object with a
/// text `key`, a `state` and a whole `until`; its state is the JSON as it
/// was written.
///
/// ```dart
/// readPresenceField('{"key":"ana","state":1,"until":5}')?.key; // ana
/// readPresenceField('not json'); // null
/// ```
PresenceField? readPresenceField(String field) {
  final answer = kitCall(op: _Op.readField, write: (arguments) => arguments.text(field));
  if (!answer.boolean()) return null;
  return PresenceField(key: answer.text(), state: answer.text(), until: answer.i64());
}

/// The change [payload] tells, or null for another shape; a payload that
/// holds both an arrival and a departure is an arrival, and an arrival
/// without a state has the state `null`.
///
/// ```dart
/// readPresenceChange('{"leave":{"ref":"r1","key":"ana"}}')?.key; // ana
/// ```
PresenceTold? readPresenceChange(String payload) {
  final answer = kitCall(
    op: _Op.readChange,
    write: (arguments) => arguments.text(payload),
  );
  return switch (answer.u8()) {
    1 => PresenceTold(ref: answer.text(), key: answer.text(), state: answer.text()),
    2 => PresenceTold(ref: answer.text(), key: answer.text(), state: null),
    _ => null,
  };
}
