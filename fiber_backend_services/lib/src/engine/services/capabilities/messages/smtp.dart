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

import 'dart:typed_data';

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';
import 'package:fiber_backend_services/src/engine/kit/capabilities/messages/mime.dart';
import 'package:fiber_backend_services/src/engine/services/call/mailbox.dart';

/// The operations of `engine_services` this file calls.
abstract final class _Op {
  /// `SMTP_MAILER`.
  static const int mailer = 0x10E0;

  /// `SMTP_SEND`.
  static const int send = 0x10E1;

  /// `SMTP_DISPOSE`.
  static const int dispose = 0x10E2;
}

/// How a connection to an SMTP server is protected.
enum SmtpProtection {
  /// TLS from the first byte, `smtps://`.
  implicitTls,

  /// Plain at first, then TLS through `STARTTLS`, which the server must
  /// offer.
  startTls,

  /// Plain all the way, for a server on this machine.
  none,
}

/// A refusal for good of an email by an SMTP server.
final class SmtpSendRefused implements Exception {
  /// The reply quoted, every address masked.
  final String message;

  /// The index in the envelope of each recipient refused as an address
  /// that does not exist; empty for a refusal of the message itself.
  final List<int> recipients;

  /// A refusal saying [message], naming the [recipients] refused.
  const SmtpSendRefused({required this.message, required this.recipients});

  @override
  String toString() => 'SmtpSendRefused: $message';
}

/// A failure to send an email that a later try may pass: a server that
/// cannot be reached, a 4xx, or a refusal of the settings, such as a
/// sender or a password the server does not take.
final class SmtpSendUnavailable implements Exception {
  /// What went wrong, every address masked.
  final String message;

  /// A failure saying [message].
  const SmtpSendUnavailable(this.message);

  @override
  String toString() => 'SmtpSendUnavailable: $message';
}

/// The mailer of an SMTP server, run in Rust by `fiber_scribe_core/services`:
/// the dialogue of an email, `STARTTLS`, the bounded reading of a reply
/// and the sessions kept between two emails, written once for every
/// language.
///
/// The host builds the email and owns its queue and its retries. The
/// message is the one the kit writes for the email, with the bytes of each
/// file in base64 between its segments, written to the server line by
/// line.
///
/// ```dart
/// final mailer = await SmtpMailerHandle.initialize(host: 'smtp.example.com', port: 587, protection: SmtpProtection.startTls, hostname: Platform.localHostname);
/// await mailer.send(sender: 'no-reply@fiber.dev', recipients: ['ada@example.com'], email: email, files: const []);
/// await mailer.dispose();
/// ```
final class SmtpMailerHandle {
  /// The number of the mailer in Rust.
  final int _handle;

  SmtpMailerHandle._({
    required String host,
    required int port,
    required SmtpProtection protection,
    required String hostname,
    String? user,
    String? password,
    Duration timeout = const Duration(seconds: 30),
    Duration limit = const Duration(seconds: 50),
    bool isAnyCertificateAccepted = false,
  }) : _handle = kitCall(
         op: _Op.mailer,
         write: (arguments) => arguments
           ..text(host)
           ..u32(port)
           ..u8(protection.index)
           ..optionalText(user)
           ..optionalText(password)
           ..text(hostname)
           ..i64(timeout.inMilliseconds)
           ..i64(limit.inMilliseconds)
           ..u8(isAnyCertificateAccepted ? 1 : 0),
       ).u64() {
    kitHandles.attach(this, _handle);
  }

  /// A mailer on the server at [host] and [port], authenticated as [user]
  /// with [password] when [user] is given, each exchange bounded by
  /// [timeout] and each email by [limit], ready; no session opens before
  /// the first [send].
  ///
  /// [hostname] is the name of this machine, which `EHLO` gives when it is
  /// a full domain name. [isAnyCertificateAccepted] accepts a certificate the
  /// system does not trust, still checking that the server holds its key;
  /// it exists for tests against a server that draws its own certificate.
  static Future<SmtpMailerHandle> initialize({
    required String host,
    required int port,
    required SmtpProtection protection,
    required String hostname,
    String? user,
    String? password,
    Duration timeout = const Duration(seconds: 30),
    Duration limit = const Duration(seconds: 50),
    bool isAnyCertificateAccepted = false,
  }) async => SmtpMailerHandle._(
    host: host,
    port: port,
    protection: protection,
    hostname: hostname,
    user: user,
    password: password,
    timeout: timeout,
    limit: limit,
    isAnyCertificateAccepted: isAnyCertificateAccepted,
  );

  /// Sends [email] from [sender] to [recipients], the envelope, which
  /// holds the blind copies the message never names, with the bytes of
  /// each of its attachments in [files], in their order.
  ///
  /// Throws a [SmtpSendRefused] when the server refuses the email for
  /// good, naming the recipients it refused as addresses that do not
  /// exist, and a [SmtpSendUnavailable] for any other failure. Throws an
  /// [ArgumentError] when [files] does not match the attachments of
  /// [email].
  Future<void> send({
    required String sender,
    required List<String> recipients,
    required MimeEmail email,
    required List<Uint8List> files,
  }) async {
    if (files.length != email.attachments.length) {
      throw ArgumentError.value(
        files.length,
        'files',
        'must carry the ${email.attachments.length} attachments of the email',
      );
    }
    final answer = await ServiceMailbox.call(_Op.send, (arguments) {
      arguments
        ..u64(_handle)
        ..text(sender)
        ..texts(recipients);
      writeMimeEmail(arguments: arguments, email: email);
      arguments.u32(files.length);
      for (final file in files) {
        arguments.bytes(file);
      }
    });
    switch (answer.u8()) {
      case 0:
        answer.end();
      case 1:
        final message = answer.text();
        throw SmtpSendRefused(
          message: message,
          recipients: [
            for (var count = answer.u32(); count > 0; count--) answer.u32(),
          ],
        );
      default:
        throw SmtpSendUnavailable(answer.text());
    }
  }

  /// Closes the sessions this mailer keeps, saying `QUIT` to each; a
  /// later [send] opens a new one.
  Future<void> dispose() async => (await ServiceMailbox.call(
    _Op.dispose,
    (arguments) => arguments.u64(_handle),
  )).u8();
}
