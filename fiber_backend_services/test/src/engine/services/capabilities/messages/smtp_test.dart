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

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fiber_backend_services/src/engine/kit.dart';
import 'package:fiber_backend_services/src/engine/services.dart';
import 'package:test/test.dart';

/// A fake SMTP server, the lines it received and the messages it took.
final class _FakeSmtp {
  final ServerSocket server;
  final List<String> received;
  final List<List<String>> messages;

  const _FakeSmtp({required this.server, required this.received, required this.messages});
}

Future<_FakeSmtp> _server(
  String? Function(String line) answer,
) async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final received = <String>[];
  final messages = <List<String>>[];
  server.listen((socket) {
    List<String>? message;
    socket.write('220 fake ESMTP\r\n');
    socket.cast<List<int>>().transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
      if (message case final body?) {
        if (line != '.') {
          body.add(line);
          return;
        }
        messages.add(body);
        message = null;
      } else {
        received.add(line);
      }
      final reply =
          answer(line) ??
          switch (line.toUpperCase()) {
            final verb when verb.startsWith('EHLO') => '250 fake\r\n',
            'DATA' => '354 go ahead\r\n',
            'QUIT' => '221 bye\r\n',
            _ => '250 ok\r\n',
          };
      if (line == 'DATA') message = [];
      socket.write(reply);
      if (line == 'QUIT') unawaited(socket.close());
    }, onError: (Object _) {});
  });
  return _FakeSmtp(server: server, received: received, messages: messages);
}

MimeEmail _email({List<MimeAttachment> attachments = const []}) => MimeEmail(
  id: '0192f0c4-1a2b-7c3d-8e4f-5a6b7c8d9e0f',
  from: const MimeAddress(email: 'no-reply@fiber.dev'),
  to: const [MimeAddress(email: 'ada@example.com')],
  subject: 'Hello',
  sentAt: DateTime.utc(2026, 10, 22, 9),
  text: 'Hi',
  attachments: attachments,
);

void main() {
  test(
    'SmtpMailerHandle sends the envelope and the message with its file',
    () async {
      final fake = await _server((_) => null);
      final server = fake.server;
      final received = fake.received;
      final messages = fake.messages;
      addTearDown(server.close);
      final mailer = await SmtpMailerHandle.initialize(
        host: '127.0.0.1',
        port: server.port,
        protection: SmtpProtection.none,
        hostname: 'mail.fiber.dev',
      );
      await mailer.send(
        sender: 'no-reply@fiber.dev',
        recipients: ['ada@example.com', 'secret@example.com'],
        email: _email(
          attachments: const [MimeAttachment(filename: 'a.txt', contentType: 'text/plain')],
        ),
        files: [Uint8List.fromList(utf8.encode('hello'))],
      );
      await mailer.dispose();

      expect(received, [
        'EHLO mail.fiber.dev',
        'MAIL FROM:<no-reply@fiber.dev>',
        'RCPT TO:<ada@example.com>',
        'RCPT TO:<secret@example.com>',
        'DATA',
        'QUIT',
      ]);
      expect(messages.single, contains('aGVsbG8='));
      expect(messages.single.join('\n'), isNot(contains('secret@example.com')));
    },
  );

  test('SmtpMailerHandle names the recipients the server refuses', () async {
    final server = (await _server(
      (line) => line == 'RCPT TO:<eve@example.com>' ? '550 5.1.1 <eve@example.com> unknown\r\n' : null,
    )).server;
    addTearDown(server.close);
    final mailer = await SmtpMailerHandle.initialize(
      host: '127.0.0.1',
      port: server.port,
      protection: SmtpProtection.none,
      hostname: 'mail.fiber.dev',
    );
    addTearDown(mailer.dispose);

    await expectLater(
      mailer.send(
        sender: 'no-reply@fiber.dev',
        recipients: ['ada@example.com', 'eve@example.com'],
        email: _email(),
        files: const [],
      ),
      throwsA(
        isA<SmtpSendRefused>()
            .having((refusal) => refusal.recipients, 'recipients', [1])
            .having(
              (refusal) => refusal.message,
              'message',
              'RCPT answered 550 5.1.1 <[redacted]> unknown',
            ),
      ),
    );
  });

  test('SmtpMailerHandle reports a server it cannot reach as unavailable', () async {
    final mailer = await SmtpMailerHandle.initialize(
      host: '127.0.0.1',
      port: 1,
      protection: SmtpProtection.none,
      hostname: 'mail.fiber.dev',
    );
    expect(
      mailer.send(
        sender: 'no-reply@fiber.dev',
        recipients: ['ada@example.com'],
        email: _email(),
        files: const [],
      ),
      throwsA(isA<SmtpSendUnavailable>()),
    );
  });
}
