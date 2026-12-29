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

/// The operation `MIME_MESSAGE` of `engine_kit::op` this file calls.
const int _messageOp = 0x0C01;

/// An address of a [MimeEmail], with the name shown beside it when it has
/// one.
///
/// The kit writes it as it is given: the host checks beforehand that the
/// address is plain and that the name holds no quote, angle bracket or line
/// break.
///
/// ```dart
/// const MimeAddress(email: 'ada@example.com', name: 'Ada Lovelace');
/// ```
final class MimeAddress {
  /// The address itself, `ada@example.com`.
  final String email;

  /// The display name, or null.
  final String? name;

  /// The address [email], shown as [name] when given.
  const MimeAddress({required this.email, this.name});
}

/// A file a [MimeEmail] carries, whose bytes the host writes itself
/// between two segments of [mimeSegments].
///
/// ```dart
/// const MimeAttachment(filename: 'invoice.pdf', contentType: 'application/pdf');
/// ```
final class MimeAttachment {
  /// The name the recipient sees.
  final String filename;

  /// The media type of the file, `application/pdf`.
  final String contentType;

  /// The file [filename], of the media type [contentType].
  const MimeAttachment({required this.filename, required this.contentType});
}

/// What [mimeSegments] builds a message from.
///
/// ```dart
/// final email = MimeEmail(
///   id: '0192f0c4-1a2b-7c3d-8e4f-5a6b7c8d9e0f',
///   from: const MimeAddress(email: 'no-reply@fiber.dev'),
///   to: const [MimeAddress(email: 'ada@example.com')],
///   subject: 'Hello',
///   sentAt: DateTime.utc(2026, 10, 1, 7, 5, 9),
///   text: 'Hi',
/// );
/// ```
final class MimeEmail {
  /// The identifier of the email, the local part of its `Message-ID`.
  final String id;

  /// The sender, whose domain names the `Message-ID`.
  final MimeAddress from;

  /// The recipients named in `To`; with none, the message says
  /// `undisclosed-recipients:;`.
  final List<MimeAddress> to;

  /// The copies named in `Cc`. A blind copy is never named.
  final List<MimeAddress> cc;

  /// The address replies go to, or null.
  final MimeAddress? replyTo;

  /// The subject, encoded as RFC 2047 words when it leaves printable ASCII.
  final String subject;

  /// The instant of the `Date` header, written in UTC to the second.
  final DateTime sentAt;

  /// The language tag of `Content-Language`, `fr`, or null.
  final String? language;

  /// The tag Amazon SES reads in `X-SES-MESSAGE-TAGS`, or null.
  final String? tag;

  /// The address of `List-Unsubscribe`, `https:` or `mailto:`, or null.
  final String? unsubscribe;

  /// The plain text body.
  final String text;

  /// The HTML body, or null for a plain text message.
  final String? html;

  /// The files, in the order the host writes their bytes.
  final List<MimeAttachment> attachments;

  /// The email [id] from [from] to [to], [cc] and nobody else, about
  /// [subject], sent at [sentAt].
  const MimeEmail({
    required this.id,
    required this.from,
    required this.subject,
    required this.sentAt,
    required this.text,
    this.to = const [],
    this.cc = const [],
    this.replyTo,
    this.language,
    this.tag,
    this.unsubscribe,
    this.html,
    this.attachments = const [],
  });
}

/// The RFC 5322 message of [email], cut where the bytes of each attachment
/// go: one segment more than [email] has attachments, the bytes of
/// attachment `i` written after segment `i`.
///
/// Every line of a segment ends with CRLF. The host writes each file in
/// base64 in lines of 76 characters, the encoding of 57 bytes each, each
/// ended by CRLF, so that a file is neither copied into the kit nor held
/// whole as text. The boundaries are drawn at random unless
/// [alternativeBoundary] or [mixedBoundary] is given, as a test does to
/// compare a message with a fixed one.
///
/// ```dart
/// final segments = mimeSegments(email);
/// final message = segments.join(); // an email without attachments
/// ```
List<String> mimeSegments(
  MimeEmail email, {
  String? alternativeBoundary,
  String? mixedBoundary,
}) {
  final answer = kitCall(
    op: _messageOp,
    write: (arguments) {
      writeMimeEmail(arguments: arguments, email: email);
      arguments
        ..optionalText(alternativeBoundary)
        ..optionalText(mixedBoundary);
    },
  );
  return [for (var count = answer.u32(); count > 0; count--) answer.text()];
}

/// Writes [email] into [arguments] as every operation that takes an email
/// reads it, up to its boundaries: the services send it by SMTP from the
/// same layout as the kit writes its message.
///
/// The `Date` is the second of [MimeEmail.sentAt], its fraction dropped.
///
/// ```dart
/// kitCall(op: op, write: (arguments) => writeMimeEmail(arguments: arguments, email: email));
/// ```
@internal
void writeMimeEmail({required KitWriter arguments, required MimeEmail email}) {
  _address(arguments: arguments, address: email.from);
  _addresses(arguments: arguments, addresses: email.to);
  _addresses(arguments: arguments, addresses: email.cc);
  arguments.u8(email.replyTo == null ? 0 : 1);
  if (email.replyTo case final replyTo?) _address(arguments: arguments, address: replyTo);
  final micros = email.sentAt.microsecondsSinceEpoch;
  arguments
    ..text(email.subject)
    ..i64(
      (micros - micros % Duration.microsecondsPerSecond) ~/ Duration.microsecondsPerSecond,
    )
    ..text(email.id)
    ..optionalText(email.language)
    ..optionalText(email.tag)
    ..optionalText(email.unsubscribe)
    ..text(email.text)
    ..optionalText(email.html)
    ..u32(email.attachments.length);
  for (final attachment in email.attachments) {
    arguments
      ..text(attachment.filename)
      ..text(attachment.contentType);
  }
}

/// Writes [address] as the kit reads it: its address, then its name.
void _address({required KitWriter arguments, required MimeAddress address}) => arguments
  ..text(address.email)
  ..optionalText(address.name);

/// Writes [addresses] as the kit reads them: their count, then each.
void _addresses({required KitWriter arguments, required List<MimeAddress> addresses}) {
  arguments.u32(addresses.length);
  for (final address in addresses) {
    _address(arguments: arguments, address: address);
  }
}
