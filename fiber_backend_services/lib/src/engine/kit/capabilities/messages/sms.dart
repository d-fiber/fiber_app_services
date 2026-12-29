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
import 'package:meta/meta.dart';

/// The operations of `engine_kit::op` this file calls.
abstract final class _Op {
  /// `SMS_MESSAGE_CHECK`.
  static const int check = 0x2F01;

  /// `SMS_ALLOW_READ`.
  static const int allow = 0x2F02;

  /// `SMS_DELIVERY_RULES`.
  static const int rules = 0x2F03;

  /// `SMS_DELIVERY_PLAN`.
  static const int plan = 0x2F04;

  /// `SMS_REASON_MASK`.
  static const int mask = 0x2F05;
}

/// What is wrong with an SMS, as [checkSms] judges it.
enum SmsVerdict {
  /// The message can be sent.
  valid,

  /// The number is not in the form E.164.
  number,

  /// The text is empty, or longer than 640 UTF-16 code units.
  text,
}

/// Judges an SMS of [text] to [to]: the number first, which must already
/// be in the form E.164, then the text, 1 to 640 UTF-16 code units, so a
/// text cannot run up a bill.
///
/// ```dart
/// checkSms(to: '+33612345678', text: 'Hello'); // SmsVerdict.valid
/// checkSms(to: '+33 6 12 34 56 78', text: 'Hello'); // SmsVerdict.number
/// ```
SmsVerdict checkSms({required String to, required String text}) =>
    SmsVerdict.values[kitCall(
      op: _Op.check,
      write: (arguments) => arguments
        ..text(to)
        ..text(text),
    ).u8()];

/// The prefixes of `SMS_ALLOW`, as [readSmsAllow] reads them.
@immutable
final class SmsAllowReading {
  /// Whether every prefix is `+` then 1 to 14 digits.
  final bool isValid;

  /// The prefixes a number must start with, or null for every number.
  final List<String>? prefixes;

  const SmsAllowReading._({required this.isValid, this.prefixes});
}

/// Reads the prefixes of `SMS_ALLOW` from [prefixes]: as given, or, when
/// [isTrimmed], each trimmed and the empty ones dropped, none left meaning
/// every number. A staging server texts only the numbers that start with
/// one of them, so a test never texts a stranger.
///
/// ```dart
/// readSmsAllow([' +33 ', ''], isTrimmed: true).prefixes; // [+33]
/// readSmsAllow(['33'], isTrimmed: false).isValid; // false
/// ```
SmsAllowReading readSmsAllow(List<String> prefixes, {required bool isTrimmed}) {
  final answer = kitCall(
    op: _Op.allow,
    write: (arguments) => arguments
      ..texts(prefixes)
      ..u8(isTrimmed ? 1 : 0),
  );
  return switch (answer.u8()) {
    0 => const SmsAllowReading._(isValid: true),
    1 => SmsAllowReading._(isValid: true, prefixes: answer.texts()),
    _ => const SmsAllowReading._(isValid: false),
  };
}

/// How much a line the delivery of an SMS logs matters.
enum SmsDeliveryLevel {
  /// What happened, as expected.
  info,

  /// Something went wrong, and the delivery went on.
  warning,
}

/// What the host answers to the last [SmsDeliveryStep].
///
/// ```dart
/// delivery.next(const SmsDeliveryAnswer.missing());
/// ```
@immutable
final class SmsDeliveryAnswer {
  final int _code;
  final String? _text;
  final int _status;

  /// Nothing to say: the first call, and after a step that asks nothing.
  const SmsDeliveryAnswer.nothing() : this._(code: 0);

  /// The marker of the message is not in the cache.
  const SmsDeliveryAnswer.missing() : this._(code: 1);

  /// The marker of the message is in the cache.
  const SmsDeliveryAnswer.found() : this._(code: 2);

  /// The cache failed, whatever it threw, for [reason].
  const SmsDeliveryAnswer.failed(String reason) : this._(code: 3, text: reason);

  /// The provider took the message.
  const SmsDeliveryAnswer.sent() : this._(code: 4);

  /// The provider refused the message for good, answering [status] and
  /// [message].
  const SmsDeliveryAnswer.refused({required String message, required int status})
    : this._(code: 5, text: message, status: status);

  /// The provider could not take the message now, or did not answer in
  /// time, saying [message].
  const SmsDeliveryAnswer.unavailable(String message) : this._(code: 6, text: message);

  const SmsDeliveryAnswer._({required this._code, this._text, this._status = 0});
}

/// What the host does next, as [SmsDelivery.next] gives it.
sealed class SmsDeliveryStep {
  const SmsDeliveryStep();
}

/// Reads the marker [key] of the cache: answer
/// [SmsDeliveryAnswer.missing], [SmsDeliveryAnswer.found] or
/// [SmsDeliveryAnswer.failed].
final class SmsDeliveryReadMarker extends SmsDeliveryStep {
  /// The key of the marker.
  final String key;

  /// The read of the marker [key].
  const SmsDeliveryReadMarker(this.key);
}

/// Writes a line of the log of the SMS, which never holds a text nor a
/// whole number; answer [SmsDeliveryAnswer.nothing].
final class SmsDeliveryLog extends SmsDeliveryStep {
  /// How much it matters.
  final SmsDeliveryLevel level;

  /// What happened.
  final String message;

  /// Its fields, in order, each a text or a number.
  final Map<String, Object> fields;

  /// The line [message] at [level], with [fields].
  const SmsDeliveryLog({required this.message, required this.level, required this.fields});
}

/// Hands the message to the provider: answer [SmsDeliveryAnswer.sent],
/// [SmsDeliveryAnswer.refused] or [SmsDeliveryAnswer.unavailable].
final class SmsDeliverySend extends SmsDeliveryStep {
  /// The send.
  const SmsDeliverySend();
}

/// Writes the marker [key], kept [lifetime]: answer
/// [SmsDeliveryAnswer.nothing] or [SmsDeliveryAnswer.failed].
final class SmsDeliveryWriteMarker extends SmsDeliveryStep {
  /// The key of the marker.
  final String key;

  /// How long the marker lasts.
  final Duration lifetime;

  /// The write of the marker [key].
  const SmsDeliveryWriteMarker({required this.key, required this.lifetime});
}

/// The delivery is over; with [isRethrown], the host throws the failure of
/// the provider again, so the queue tries the message later.
final class SmsDeliveryEnd extends SmsDeliveryStep {
  /// Whether the failure of the provider is thrown again.
  final bool isRethrown;

  /// The end of the delivery.
  const SmsDeliveryEnd({required this.isRethrown});
}

/// A line the rules of the engine write, after the fields of the message.
final class _Said {
  final SmsDeliveryLevel level;
  final String message;

  /// Whether the status of a refusal follows.
  final bool isStatus;

  /// 0 the reason left out, 2 masked by the engine; 1 is no longer given.
  final int reason;

  const _Said({required this.message, required this.level, required this.isStatus, required this.reason});
}

/// What the host does once it heard something at a stage.
final class _Rule {
  final _Said? said;

  /// 0 read the marker, 1 send, 2 write the marker, 3 end, 4 end and throw again.
  final int next;

  const _Rule({required this.next, this.said});
}

/// The rules of a delivery, the same for every message, read from the
/// engine once.
final class _Rules {
  static final _Rules current = _Rules._read();

  /// The prefix of the key of the marker of a message, before its
  /// identifier.
  final String markerPrefix;

  /// How long the marker of a sent message lasts.
  final Duration lifetime;

  /// The names of the fields every line starts with: the identifier, the
  /// template when the message has one, the number masked.
  final List<String> fields;

  /// The rules by `stage * 16 + heard`.
  final List<_Rule?> _table;

  _Rules._({required this.markerPrefix, required this.lifetime, required this.fields, required this._table});

  factory _Rules._read() {
    final answer = kitCall(op: _Op.rules, write: (_) {});
    final markerPrefix = answer.text();
    final lifetime = Duration(milliseconds: answer.i64());
    final fields = answer.texts();
    final table = List<_Rule?>.filled(64, null);
    for (var left = answer.u32(); left > 0; left--) {
      final stage = answer.u8();
      final heard = answer.u8();
      final said = answer.u8() == 0
          ? null
          : _Said(
              level: SmsDeliveryLevel.values[answer.u8()],
              message: answer.text(),
              isStatus: answer.u8() == 1,
              reason: answer.u8(),
            );
      table[stage * 16 + heard] = _Rule(said: said, next: answer.u8());
    }
    return _Rules._(markerPrefix: markerPrefix, lifetime: lifetime, fields: fields, table: table);
  }

  _Rule? at({required int stage, required int heard}) =>
      heard < 0 || heard > 15 || stage > 3 ? null : _table[stage * 16 + heard];
}

/// The delivery of one SMS, decided by the engine: whether its number may
/// be texted, whether a retry already sent it, what each answer of the
/// provider leaves behind, and every line of its log, the number masked.
///
/// The rules are the same for every message and read from the engine once;
/// what depends on the message is one call, and every reason, the words of
/// a provider that refused it or could not take it as those of a cache
/// that failed, is masked by the engine. A refusal for good leaves no
/// marker. The host
/// does the reading and the writing: [next] takes the answer to the last
/// step and gives the next one, until an [SmsDeliveryEnd].
///
/// ```dart
/// final delivery = SmsDelivery(id: message.id, to: '+33612345678');
/// var step = delivery.next(const SmsDeliveryAnswer.nothing());
/// ```
final class SmsDelivery {
  final bool _isHeld;
  final String _key;
  final Map<String, Object> _fields;

  /// 0 start, 1 marker read, 2 sent, 3 marker written.
  int _stage = 0;

  /// The step that follows the line given last, if any.
  int? _then;
  bool _isOver = false;

  /// The delivery of the message [id] to [to], a number in the form E.164,
  /// written by [template] unless null, texted only when it starts with
  /// one of [allowed] unless null.
  factory SmsDelivery({required String id, required String to, String? template, List<String>? allowed}) {
    final plan = kitCall(
      op: _Op.plan,
      write: (arguments) {
        arguments
          ..text(to)
          ..u8(allowed == null ? 0 : 1);
        if (allowed != null) arguments.texts(allowed);
      },
    );
    final isHeld = plan.u8() == 1;
    final rules = _Rules.current;
    final names = rules.fields;
    final fields = <String, Object>{names[0]: id, if (template != null) names[1]: template, names[2]: plan.text()};
    return SmsDelivery._(isHeld: isHeld, key: '${rules.markerPrefix}$id', fields: fields);
  }

  SmsDelivery._({required this._isHeld, required this._key, required this._fields});

  /// Takes [answer] to the last step and gives the next one.
  ///
  /// Throws a [StateError] when the answer is not one the last step asks
  /// for, or once the delivery is over.
  SmsDeliveryStep next(SmsDeliveryAnswer answer) {
    if (_isOver) throw StateError('The SMS delivery is over.');
    if (_then case final then?) {
      if (answer._code != 0) throw StateError('A line of the log is answered with nothing.');
      _then = null;
      return _go(then);
    }
    final heard = switch ((_stage * 16) + answer._code) {
      0 => _isHeld ? 1 : 0,
      17 => 2,
      18 => 3,
      19 || 51 => 4,
      36 => 5,
      37 => 6,
      38 => 7,
      48 => 8,
      _ => -1,
    };
    final rule =
        _Rules.current.at(stage: _stage, heard: heard) ?? (throw StateError('The SMS delivery cannot hear that now.'));
    final said = rule.said;
    if (said == null) return _go(rule.next);
    _then = rule.next;
    if (!said.isStatus && said.reason == 0) {
      return SmsDeliveryLog(message: said.message, level: said.level, fields: _fields);
    }
    final fields = {..._fields};
    if (said.isStatus) fields['status'] = answer._status;
    final reason = answer._text ?? '';
    if (said.reason == 2) fields['reason'] = kitCall(op: _Op.mask, write: (arguments) => arguments.text(reason)).text();
    return SmsDeliveryLog(message: said.message, level: said.level, fields: fields);
  }

  SmsDeliveryStep _go(int next) {
    switch (next) {
      case 0:
        _stage = 1;
        return SmsDeliveryReadMarker(_key);
      case 1:
        _stage = 2;
        return const SmsDeliverySend();
      case 2:
        _stage = 3;
        return SmsDeliveryWriteMarker(key: _key, lifetime: _Rules.current.lifetime);
      default:
        _isOver = true;
        return SmsDeliveryEnd(isRethrown: next == 4);
    }
  }
}
