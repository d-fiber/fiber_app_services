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

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fiber_backend_services/capabilities.dart';
import 'package:fiber_backend_services/types.dart';
import 'package:test/test.dart';

import '../support/fake_smtp_server.dart';
import '../support/mail_environment.dart';

Future<SmtpMailer> _mailer(String url) => SmtpMailer.initialize(
  url: MailUrl.parse(url),
  timeout: const Duration(seconds: 5),
  isAnyCertificateAccepted: true,
);

Email _email({required String subject, String to = 'ada@example.com'}) => Email(
  to: [MailAddress(email: to, name: 'Ada Lovelace')],
  subject: subject,
  text: 'Votre code est 123456.\n.\nÀ bientôt.',
  html: '<p>Votre code est <b>123456</b>.</p>',
  from: MailAddress(email: 'no-reply@fiber.dev', name: 'Équipe Fiber'),
);

void main() {
  test(
    'delivers copies and blind copies, naming no blind copy in a header',
    () async {
      final subject = 'Copies ${Identifier.next()}';
      await (await _mailer(smtpTestUrl())).send(
        Email(
          to: [MailAddress(email: 'ada@example.com')],
          cc: [MailAddress(email: 'grace@example.com', name: 'Grace')],
          bcc: [MailAddress(email: 'secret-auditor@example.com')],
          subject: subject,
          text: 'Monthly news.',
          from: MailAddress(email: 'no-reply@fiber.dev'),
          unsubscribe: Uri.parse('https://app.example.com/unsubscribe?t=abc'),
        ),
      );
      final received = await receivedWithSubject(subject);
      final source = await receivedSource(received['ID']! as String);
      final sent = source.substring(source.indexOf('\nFrom: '));
      final headers = sent.substring(0, sent.indexOf('\r\n\r\n'));

      expect(
        ((received['Cc']! as List).single as Map)['Address'],
        'grace@example.com',
      );
      expect(
        ((received['Bcc']! as List).single as Map)['Address'],
        'secret-auditor@example.com',
        reason: 'the blind copy was delivered through the envelope',
      );
      expect(sent, isNot(contains('secret-auditor')));
      expect(
        headers,
        isNot(contains(RegExp('^bcc:', caseSensitive: false, multiLine: true))),
      );
      expect(
        headers,
        contains(
          'List-Unsubscribe: <https://app.example.com/unsubscribe?t=abc>\r\n'
          'List-Unsubscribe-Post: List-Unsubscribe=One-Click',
        ),
      );
    },
  );

  test(
    'delivers over STARTTLS, with authentication, both bodies intact',
    () async {
      final subject = 'Code de connexion ${Identifier.next()}';
      await (await _mailer(smtpTestUrl())).send(_email(subject: subject));
      final received = await receivedWithSubject(subject);
      expect(received['Subject'], subject);
      expect(received['Text'], contains('À bientôt.'));
      expect(received['HTML'], contains('<b>123456</b>'));
      expect((received['From']! as Map)['Name'], 'Équipe Fiber');
      expect(
        ((received['To']! as List).single as Map)['Address'],
        'ada@example.com',
      );
    },
  );

  test('delivers a file as an attachment, its accented name intact', () async {
    final subject = 'Facture ${Identifier.next()}';
    await (await _mailer(smtpTestUrl())).send(
      _email(subject: subject).withAttachments([
        MailAttachment(
          bytes: Uint8List.fromList(utf8.encode('%PDF-1.7 a receipt')),
          filename: 'facture été.pdf',
          contentType: 'application/pdf',
        ),
      ]),
    );
    final received = await receivedWithSubject(subject);
    final attachment = (received['Attachments']! as List).single as Map;
    expect(attachment['FileName'], 'facture été.pdf');
    expect(attachment['ContentType'], 'application/pdf');
    expect(attachment['Size'], 18);
    expect(received['HTML'], contains('<b>123456</b>'));
  });

  test(
    'delivers over a plain connection to a server on this machine',
    () async {
      final subject = 'Plain ${Identifier.next()}';
      final plain = Uri.parse(
        smtpTestUrl(),
      ).replace(userInfo: '', queryParameters: {'tls': 'none'});
      await (await _mailer('$plain')).send(_email(subject: subject));
      expect((await receivedWithSubject(subject))['Subject'], subject);
    },
  );

  test(
    'reports a recipient the server refuses as refused for good',
    () async => expect(
      () async => (await _mailer(
        smtpTestUrl(),
      )).send(_email(subject: 'Refused', to: 'eve@refused.test')),
      throwsA(
        isA<MailRefused>().having(
          (refusal) => refusal.recipients.map((to) => to.email).toList(),
          'the recipient refused',
          ['eve@refused.test'],
        ),
      ),
    ),
  );

  test(
    'refuses the certificate Mailpit draws itself unless told to accept any',
    () async {
      final subject = 'Untrusted ${Identifier.next()}';
      final mailer = await SmtpMailer.initialize(
        url: MailUrl.parse(smtpTestUrl()),
        timeout: const Duration(seconds: 5),
      );
      addTearDown(mailer.dispose);
      await expectLater(
        mailer.send(_email(subject: subject)),
        throwsA(
          isA<MailUnavailable>().having(
            (failure) => failure.message,
            'message',
            allOf(contains('failed TLS'), contains('certificate')),
          ),
        ),
      );
    },
  );

  test(
    'reports a server it cannot reach as unavailable',
    () async => expect(
      () async => (await _mailer('smtp://127.0.0.1:1?tls=none')).send(_email(subject: 'Nowhere')),
      throwsA(isA<MailUnavailable>()),
    ),
  );

  test('sends nothing to a server that does not offer STARTTLS', () async {
    final server = await FakeSmtpServer.start();
    addTearDown(server.dispose);
    final url = server.url.replaceFirst('smtp://', 'smtp://user:secret@').replaceFirst('?tls=none', '');
    await expectLater(
      (await _mailer(url)).send(_email(subject: 'Downgrade')),
      throwsA(isA<MailUnavailable>()),
      reason: 'a server without STARTTLS is a setting to fix, not a bad email',
    );
    expect(
      server.received.where(
        (line) => line.startsWith('AUTH') || line.startsWith('MAIL'),
      ),
      isEmpty,
    );
  });

  test('gives up on an email that outlasts its limit', () async {
    final server = await FakeSmtpServer.start(
      lineDelay: const Duration(milliseconds: 300),
    );
    addTearDown(server.dispose);
    final mailer = await SmtpMailer.initialize(
      url: MailUrl.parse(server.url),
      limit: const Duration(seconds: 1),
    );
    addTearDown(mailer.dispose);
    final stopwatch = Stopwatch()..start();
    await expectLater(
      mailer.send(_email(subject: 'Slow')),
      throwsA(isA<MailUnavailable>()),
    );
    expect(stopwatch.elapsed, lessThan(const Duration(milliseconds: 1500)));
    expect(server.messages, isEmpty);
  });

  test('gives up on a TLS handshake the server never answers', () async {
    final silent = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final held = <Socket>[];
    silent.listen(held.add);
    addTearDown(() async {
      for (final socket in held) {
        socket.destroy();
      }
      await silent.close();
    });
    final mailer = await SmtpMailer.initialize(
      url: MailUrl.parse('smtps://127.0.0.1:${silent.port}'),
      timeout: const Duration(seconds: 1),
    );
    final stopwatch = Stopwatch()..start();
    await expectLater(
      mailer.send(_email(subject: 'Silent')).timeout(const Duration(seconds: 10), onTimeout: () {}),
      throwsA(isA<MailUnavailable>()),
    );
    expect(stopwatch.elapsed, lessThan(const Duration(seconds: 5)));
  });

  test('refuses a reply to STARTTLS followed by bytes in the clear', () async {
    final server = await FakeSmtpServer.start(
      answer: (line) => switch (line.toUpperCase()) {
        final verb when verb.startsWith('EHLO') => '250-fake\r\n250 STARTTLS\r\n',
        'STARTTLS' => '220 go ahead\r\n250-injected\r\n250 AUTH PLAIN\r\n',
        _ => null,
      },
    );
    addTearDown(server.dispose);
    final url = server.url.replaceFirst('?tls=none', '');
    await expectLater(
      (await _mailer(url)).send(_email(subject: 'Injected')),
      throwsA(
        isA<MailUnavailable>().having(
          (failure) => failure.message,
          'message',
          contains('STARTTLS'),
        ),
      ),
    );
  });

  group('a 5xx from the server', () {
    late FakeSmtpServer server;

    Future<void> start({required String verb, required String reply}) async {
      server = await FakeSmtpServer.start(
        answer: (line) => line.toUpperCase().startsWith(verb) ? reply : null,
      );
      addTearDown(server.dispose);
    }

    String withPassword() => server.url.replaceFirst('smtp://', 'smtp://user:secret@');

    test('on the password is unavailable, and sends nothing', () async {
      await start(verb: 'AUTH', reply: '535 5.7.8 bad credentials\r\n');
      await expectLater(
        (await _mailer(withPassword())).send(_email(subject: 'Password')),
        throwsA(isA<MailUnavailable>()),
      );
      expect(server.received.where((line) => line.startsWith('MAIL')), isEmpty);
    });

    test('on the sender is unavailable', () async {
      await start(verb: 'MAIL', reply: '550 5.7.1 sender not allowed\r\n');
      await expectLater(
        (await _mailer(server.url)).send(_email(subject: 'Sender')),
        throwsA(isA<MailUnavailable>()),
      );
    });

    test('on the greeting is unavailable', () async {
      server = await FakeSmtpServer.start(greeting: '554 no service\r\n');
      addTearDown(server.dispose);
      await expectLater(
        (await _mailer(server.url)).send(_email(subject: 'Greeting')),
        throwsA(isA<MailUnavailable>()),
      );
    });

    test('on the message is a refusal for good that names it', () async {
      await start(verb: '.', reply: '554 5.6.0 message refused\r\n');
      await expectLater(
        (await _mailer(server.url)).send(_email(subject: 'Message')),
        throwsA(
          isA<MailRefused>().having(
            (refusal) => refusal.message,
            'message',
            startsWith('message answered 554'),
          ),
        ),
      );
    });

    test('keeps the addresses the server quotes out of its message', () async {
      await start(
        verb: 'RCPT',
        reply: '550 5.1.1 <ada@example.com>: Recipient address rejected\r\n',
      );
      await expectLater(
        (await _mailer(server.url)).send(_email(subject: 'Quoted')),
        throwsA(
          isA<MailRefused>().having(
            (refusal) => refusal.message,
            'message',
            allOf(
              isNot(contains('ada@example.com')),
              contains('Recipient address rejected'),
            ),
          ),
        ),
      );
    });

    test('on the start of the message is a refusal for good', () async {
      await start(verb: 'DATA', reply: '554 5.5.1 no valid recipients\r\n');
      await expectLater(
        (await _mailer(server.url)).send(_email(subject: 'Data')),
        throwsA(isA<MailRefused>()),
      );
    });
  });

  group('a session kept between two emails', () {
    Iterable<String> starting({required FakeSmtpServer server, required String verb}) =>
        server.received.where((line) => line.startsWith(verb));

    test('carries the next email without saying hello again', () async {
      final server = await FakeSmtpServer.start();
      addTearDown(server.dispose);
      final mailer = await _mailer(server.url);
      addTearDown(mailer.dispose);

      await mailer.send(_email(subject: 'First'));
      await mailer.send(_email(subject: 'Second'));

      expect(server.messages, hasLength(2));
      expect(starting(server: server, verb: 'EHLO'), hasLength(1));
    });

    test('is replaced when it fails before the message', () async {
      var senders = 0;
      final server = await FakeSmtpServer.start(
        answer: (line) => line.startsWith('MAIL') && ++senders == 2 ? '421 4.4.2 idle for too long\r\n' : null,
      );
      addTearDown(server.dispose);
      final mailer = await _mailer(server.url);
      addTearDown(mailer.dispose);

      await mailer.send(_email(subject: 'First'));
      await mailer.send(_email(subject: 'Second'));

      expect(server.messages, hasLength(2));
      expect(starting(server: server, verb: 'EHLO'), hasLength(2));
    });

    test('is not tried again once the message was sent', () async {
      var messages = 0;
      final server = await FakeSmtpServer.start(
        answer: (line) => line == '.' && ++messages == 2 ? '451 4.3.0 try again later\r\n' : null,
      );
      addTearDown(server.dispose);
      final mailer = await _mailer(server.url);
      addTearDown(mailer.dispose);

      await mailer.send(_email(subject: 'First'));
      await expectLater(
        mailer.send(_email(subject: 'Second')),
        throwsA(isA<MailUnavailable>()),
      );

      expect(server.messages, hasLength(2));
      expect(starting(server: server, verb: 'MAIL'), hasLength(2));
    });

    test('is closed with the mailer', () async {
      final server = await FakeSmtpServer.start();
      addTearDown(server.dispose);
      final mailer = await _mailer(server.url);

      await mailer.send(_email(subject: 'First'));
      await mailer.dispose();

      expect(starting(server: server, verb: 'QUIT'), hasLength(1));
    });

    test('is closed once a slow server answered QUIT', () async {
      final server = await FakeSmtpServer.start(
        lineDelay: const Duration(milliseconds: 50),
      );
      addTearDown(server.dispose);
      final mailer = await _mailer(server.url);

      await mailer.send(_email(subject: 'First'));
      await mailer.dispose();

      expect(
        starting(server: server, verb: 'QUIT'),
        hasLength(1),
        reason: 'the mailer closed before the server read its QUIT',
      );
    });
  });

  group('a server that does not stop talking', () {
    test('is cut off after one overlong line', () async {
      final server = await FakeSmtpServer.start(
        greeting: '220 ${'x' * 1000000}',
      );
      addTearDown(server.dispose);
      final stopwatch = Stopwatch()..start();
      await expectLater(
        (await _mailer(server.url)).send(_email(subject: 'Endless line')),
        throwsA(isA<MailUnavailable>()),
      );
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 2)));
    });

    test('is cut off once it sent more than was read', () async {
      final server = await FakeSmtpServer.start(
        answer: (line) => line.startsWith('EHLO') ? '250 fake\r\n${'250 more\r\n' * 300000}' : null,
      );
      addTearDown(server.dispose);
      await expectLater(
        (await _mailer(server.url)).send(_email(subject: 'Flood')),
        throwsA(
          isA<MailUnavailable>().having(
            (failure) => failure.message,
            'message',
            contains('more than'),
          ),
        ),
      );
    });

    test('is cut off after too many lines in one reply', () async {
      final server = await FakeSmtpServer.start(
        greeting: '${'220-more\r\n' * 20000}220 done\r\n',
      );
      addTearDown(server.dispose);
      await expectLater(
        (await _mailer(server.url)).send(_email(subject: 'Endless reply')),
        throwsA(isA<MailUnavailable>()),
      );
      expect(server.received.where((line) => line.startsWith('EHLO')), isEmpty);
    });
  });

  test('gives EHLO the host name or the address of the connection', () async {
    final server = await FakeSmtpServer.start();
    addTearDown(server.dispose);
    await (await _mailer(server.url)).send(_email(subject: 'Hello name'));
    expect(
      server.received.first,
      anyOf('EHLO ${Platform.localHostname}', 'EHLO [127.0.0.1]'),
    );
  });
}
