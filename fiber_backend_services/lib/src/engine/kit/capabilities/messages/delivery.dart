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
import 'package:meta/meta.dart';

/// The operations of `engine_kit::op` this file calls.
abstract final class _Op {
  /// `MAIL_DELIVERY_OPEN`.
  static const int open = 0x2601;

  /// `MAIL_DELIVERY_NEXT`.
  static const int next = 0x2602;
}

/// An address as an email holds it: the [email] and its display [name].
///
/// Two are the same recipient when both the address and the name are.
@immutable
final class MailDeliveryAddress {
  /// The address, as written.
  final String email;

  /// The display name, or none.
  final String? name;

  /// The address [email] shown as [name], if any.
  const MailDeliveryAddress({required this.email, this.name});
}

/// How much a line the delivery logs matters.
enum MailDeliveryLevel {
  /// What happened, as expected.
  info,

  /// Something went wrong, and the delivery went on.
  warning,

  /// Something went wrong, and an email or a recipient is lost.
  error,
}

/// How a send ended, as the callbacks of the mail hear it.
enum MailDeliveryOutcome {
  /// The server took the email.
  sent,

  /// The server refused it for good.
  refused,

  /// The server could not be reached, or asked to come back later.
  failed,
}

/// What the host answers to the last [MailDeliveryStep].
///
/// ```dart
/// delivery.next(const MailDeliveryAnswer.missing());
/// ```
@immutable
final class MailDeliveryAnswer {
  final int _code;
  final String? _text;
  final List<MailDeliveryAddress> _addresses;

  /// Nothing to say: the first call, and after a step that asks nothing.
  const MailDeliveryAnswer.nothing() : this._(code: 0);

  /// The marker of the email is not in the cache.
  const MailDeliveryAnswer.missing() : this._(code: 1);

  /// The marker of the email is in the cache.
  const MailDeliveryAnswer.found() : this._(code: 2);

  /// The cache or the suppression list failed, for [reason].
  const MailDeliveryAnswer.failed(String reason) : this._(code: 3, text: reason);

  /// The addresses the suppression list holds.
  const MailDeliveryAnswer.suppressed(List<MailDeliveryAddress> addresses) : this._(code: 4, addresses: addresses);

  /// Every attachment was read.
  const MailDeliveryAnswer.loaded() : this._(code: 5);

  /// The attachment named [filename] is gone from its bucket.
  const MailDeliveryAnswer.gone(String filename) : this._(code: 6, text: filename);

  /// The server took the email.
  const MailDeliveryAnswer.sent() : this._(code: 7);

  /// The server refused the email with [message], for [recipients], or for
  /// all of them when it names none.
  const MailDeliveryAnswer.refused({required String message, required List<MailDeliveryAddress> recipients})
    : this._(code: 8, text: message, addresses: recipients);

  /// The server could not be reached, saying [message].
  const MailDeliveryAnswer.unavailable(String message) : this._(code: 9, text: message);

  const MailDeliveryAnswer._({required this._code, this._text, this._addresses = const []});

  void _write(KitWriter arguments) {
    arguments.u8(_code);
    if (_text case final text?) arguments.text(text);
    if (_code == 4 || _code == 8) _writeAddresses(arguments: arguments, addresses: _addresses);
  }
}

/// What the host does next, as [MailDelivery.next] gives it.
sealed class MailDeliveryStep {
  const MailDeliveryStep();
}

/// Reads the marker [key] of the cache: answer
/// [MailDeliveryAnswer.missing], [MailDeliveryAnswer.found] or
/// [MailDeliveryAnswer.failed].
final class MailDeliveryReadMarker extends MailDeliveryStep {
  /// The key of the marker.
  final String key;

  /// The read of the marker [key].
  const MailDeliveryReadMarker(this.key);
}

/// Writes a line of the log of the mail, which never holds an address;
/// answer [MailDeliveryAnswer.nothing].
final class MailDeliveryLog extends MailDeliveryStep {
  /// How much it matters.
  final MailDeliveryLevel level;

  /// What happened.
  final String message;

  /// Its fields, in order, each a text or a count.
  final Map<String, Object> fields;

  /// The line [message] at [level], with [fields].
  const MailDeliveryLog({required this.message, required this.level, required this.fields});
}

/// Asks the suppression list which of the [recipients] it holds: answer
/// [MailDeliveryAnswer.suppressed] or [MailDeliveryAnswer.failed].
final class MailDeliveryReadSuppressed extends MailDeliveryStep {
  /// The positions of the recipients, in order.
  final List<int> recipients;

  /// The read of the list for [recipients].
  const MailDeliveryReadSuppressed(this.recipients);
}

/// Reads the attachments, in order, until one is gone: answer
/// [MailDeliveryAnswer.loaded] or [MailDeliveryAnswer.gone].
final class MailDeliveryLoadFiles extends MailDeliveryStep {
  /// The read of the attachments.
  const MailDeliveryLoadFiles();
}

/// Sends the email to the [recipients]: answer [MailDeliveryAnswer.sent],
/// [MailDeliveryAnswer.refused] or [MailDeliveryAnswer.unavailable].
final class MailDeliverySend extends MailDeliveryStep {
  /// The positions of the recipients, in order.
  final List<int> recipients;

  /// The send to [recipients].
  const MailDeliverySend(this.recipients);
}

/// Writes the marker [key], kept [lifetime]: answer
/// [MailDeliveryAnswer.nothing] or [MailDeliveryAnswer.failed].
final class MailDeliveryWriteMarker extends MailDeliveryStep {
  /// The key of the marker.
  final String key;

  /// How long the marker lasts.
  final Duration lifetime;

  /// The write of the marker [key].
  const MailDeliveryWriteMarker({required this.key, required this.lifetime});
}

/// Puts the address at [refused] among those of the last refusal on the
/// suppression list, for [reason]: answer [MailDeliveryAnswer.nothing] or
/// [MailDeliveryAnswer.failed].
final class MailDeliverySuppress extends MailDeliveryStep {
  /// The position of the address in the last refusal.
  final int refused;

  /// Why, the words of the server.
  final String reason;

  /// The suppression of the address at [refused].
  const MailDeliverySuppress({required this.refused, required this.reason});
}

/// Tells the callbacks of [outcome] the email sent to the [recipients];
/// answer [MailDeliveryAnswer.nothing].
final class MailDeliveryTell extends MailDeliveryStep {
  /// How the send ended.
  final MailDeliveryOutcome outcome;

  /// The positions of the recipients, in order.
  final List<int> recipients;

  /// Why, for a refusal or a failure.
  final String? reason;

  /// The [outcome] for [recipients], because of [reason].
  const MailDeliveryTell({required this.outcome, required this.recipients, this.reason});
}

/// The delivery is over; with [isRethrown], the host throws the failure of
/// the server again, so the job is tried later.
final class MailDeliveryEnd extends MailDeliveryStep {
  /// Whether the failure of the server is thrown again.
  final bool isRethrown;

  /// The end of the delivery.
  const MailDeliveryEnd({required this.isRethrown});
}

/// The delivery of one email, decided by the engine step by step: which
/// recipients it still goes to, when it is not sent at all, how a refusal
/// of some recipients sends it again to the others, and what each outcome
/// leaves behind.
///
/// The host does the reading and the writing: [next] takes the answer to
/// the last step and gives the next one, until a [MailDeliveryEnd].
/// Recipients are named by their position among those given to the
/// constructor, the `To`, `Cc` and `Bcc` of the email in that order.
///
/// ```dart
/// final delivery = MailDelivery(
///   id: email.id,
///   recipients: [const MailDeliveryAddress('ada@example.com')],
///   isSuppressed: false,
/// );
/// var step = delivery.next(const MailDeliveryAnswer.nothing());
/// ```
final class MailDelivery {
  final int _handle;
  bool _isClosed = false;

  /// The delivery of the email [id] to [recipients], only to the domains
  /// [allowed] unless null, as `readMailDomains` gives them, and through
  /// the suppression list when [isSuppressed].
  factory MailDelivery({
    required String id,
    required List<MailDeliveryAddress> recipients,
    required bool isSuppressed,
    List<String>? allowed,
  }) => MailDelivery._(
    kitCall(
      op: _Op.open,
      write: (arguments) {
        arguments.text(id);
        _writeAddresses(arguments: arguments, addresses: recipients);
        arguments.u8(allowed == null ? 0 : 1);
        if (allowed != null) arguments.texts(allowed);
        arguments.u8(isSuppressed ? 1 : 0);
      },
    ).u64(),
  );

  MailDelivery._(this._handle) {
    kitHandles.attach(this, _handle, detach: this);
  }

  /// Takes [answer] to the last step and gives the next one.
  ///
  /// Throws a [KitFailure] when the answer is not one the last step asks
  /// for, and a [StateError] once the delivery is closed.
  MailDeliveryStep next(MailDeliveryAnswer answer) {
    if (_isClosed) throw StateError('The mail delivery is closed.');
    final step = kitCall(
      op: _Op.next,
      write: (arguments) {
        arguments.u64(_handle);
        answer._write(arguments);
      },
    );
    return switch (step.u8()) {
      0 => MailDeliveryReadMarker(step.text()),
      1 => _log(step),
      2 => MailDeliveryReadSuppressed(_positions(step)),
      3 => const MailDeliveryLoadFiles(),
      4 => MailDeliverySend(_positions(step)),
      5 => MailDeliveryWriteMarker(
        key: step.text(),
        lifetime: Duration(milliseconds: step.i64()),
      ),
      6 => MailDeliverySuppress(refused: step.u32(), reason: step.text()),
      7 => MailDeliveryTell(
        outcome: MailDeliveryOutcome.values[step.u8()],
        recipients: _positions(step),
        reason: step.optionalText(),
      ),
      8 => const MailDeliveryEnd(isRethrown: false),
      _ => const MailDeliveryEnd(isRethrown: true),
    };
  }

  /// Frees the delivery in the engine; calling it again does nothing.
  void close() {
    if (_isClosed) return;
    _isClosed = true;
    kitHandles.detach(this);
    kitRelease(_handle);
  }
}

MailDeliveryLog _log(KitReader step) {
  final level = MailDeliveryLevel.values[step.u8()];
  final message = step.text();
  final fields = <String, Object>{
    for (var left = step.u32(); left > 0; left--) step.text(): step.u8() == 0 ? step.text() : step.u64(),
  };
  return MailDeliveryLog(message: message, level: level, fields: fields);
}

List<int> _positions(KitReader step) => [for (var left = step.u32(); left > 0; left--) step.u32()];

void _writeAddresses({required KitWriter arguments, required List<MailDeliveryAddress> addresses}) {
  arguments.u32(addresses.length);
  for (final address in addresses) {
    arguments
      ..text(address.email)
      ..optionalText(address.name);
  }
}
