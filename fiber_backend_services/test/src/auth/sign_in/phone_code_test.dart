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

import 'package:fiber_backend_services/fiber_backend_services.dart';
import 'package:fiber_backend_services/src/auth/tables/gen/database.dart';
import 'package:test/test.dart';

import '../support/auth_harness.dart';

void main() {
  final user = testRole(name: 'user');
  final thrifty = testRole(
    name: 'thrifty-${Identifier.next().substring(28)}',
    smsPerHour: 2,
  );
  final silent = testRole(name: 'silent', phonePrefixes: const []);
  final worded = AuthClientBuilder('worded')
    ..phonePrefix('+33')
    ..smsText((sms) => 'Ton code est ${sms.secret}.');

  setUp(() => startAuth([user, thrifty, silent, worded]));
  tearDown(closeAuth);

  Future<SignInResult> askCode({required AuthClient role, required String phone, required DeviceProof device}) =>
      asRequest(() => role.signIn.phoneCode(phone: phone, device: device));

  Future<SignInResult> confirm({required SignInResult pending, required String phone, required DeviceProof device}) =>
      asRequest(
        () => user.signIn.confirm(
          challenge: (pending as ChallengeRequired).challenge,
          code: lastSmsCode(phone),
          device: device,
        ),
      );

  test('creates the account of a new number, then signs it in', () async {
    final phone = freshPhone();
    final device = freshDevice();
    final pending = await askCode(role: user, phone: phone, device: device);
    final sms = sentSms().single;
    expect(sms.to, phone);
    expect(
      sms.text,
      endsWith('@app.example.com #${lastSmsCode(phone)}'),
      reason: 'the code is bound to the site the phone offers it to',
    );
    final created = await confirm(pending: pending, phone: phone, device: device);
    expect((created as SignedIn).isCreated, isTrue);
    final account = await accountTable.key(created.session.accountId).get();
    expect(account?.phone, phone);
    expect(account?.phoneVerifiedAt != null, true);
    expect(account?.email, null);

    final again = await askCode(role: user, phone: phone, device: freshDevice());
    final signedIn = await confirm(pending: again, phone: phone, device: freshDevice());
    expect(signedIn, isA<SignInRefused>(), reason: 'wrong device');
    final device2 = freshDevice();
    final third = await askCode(role: user, phone: phone, device: device2);
    final opened = await confirm(pending: third, phone: phone, device: device2);
    expect((opened as SignedIn).isCreated, false);
    expect(opened.session.accountId, created.session.accountId);
  });

  test('reads a number however it is spaced', () async {
    final phone = freshPhone();
    final spaced =
        '${phone.substring(0, 3)} ${phone.substring(3, 4)} '
        '${phone.substring(4, 8)}-${phone.substring(8)}';
    final pending = await askCode(role: user, phone: spaced, device: freshDevice());
    expect(pending, isA<ChallengeRequired>());
    expect(sentSms().single.to, phone);
  });

  test('texts no number outside the prefixes of its role', () async {
    for (final each in [
      _Unreached(role: user, phone: '+447700900123'),
      _Unreached(role: user, phone: '06 12 34 56 78'),
      _Unreached(role: silent, phone: freshPhone()),
    ]) {
      final role = each.role;
      final phone = each.phone;
      final result = await askCode(role: role, phone: phone, device: freshDevice());
      expect(
        (result as SignInRefused).reason,
        SignInRefusal.invalidInput,
        reason: '${role.name} $phone',
      );
    }
    expect(sentSms(), isEmpty);
  });

  test('sends three codes a quarter of an hour to one number', () async {
    final phone = freshPhone();
    for (var sent = 0; sent < 3; sent++) {
      await askCode(role: user, phone: phone, device: freshDevice());
    }
    final fourth = await askCode(role: user, phone: phone, device: freshDevice());
    expect((fourth as SignInRefused).reason, SignInRefusal.tooManyAttempts);
    expect(sentSms(), hasLength(3));
  });

  test('stops at the hourly budget of its role, whatever the number', () async {
    await askCode(role: thrifty, phone: freshPhone(), device: freshDevice());
    await askCode(role: thrifty, phone: freshPhone(), device: freshDevice());
    final third = await askCode(role: thrifty, phone: freshPhone(), device: freshDevice());
    expect((third as SignInRefused).reason, SignInRefusal.tooManyAttempts);
    expect(sentSms(), hasLength(2));
  });

  test('words the SMS as its role says, the origin line kept', () async {
    final phone = freshPhone();
    await askCode(role: worded, phone: phone, device: freshDevice());
    final code = lastSmsCode(phone);
    expect(
      sentSms().single.text,
      'Ton code est $code.\n\n@app.example.com #$code',
    );
  });

  test('refuses a code while the SMS is closed, before anything is counted or issued', () async {
    // Arrange
    SmsCapability.reset();
    final phone = freshPhone();

    // Act
    final results = [
      for (var asked = 0; asked < 4; asked++) await askCode(role: user, phone: phone, device: freshDevice()),
    ];

    // Assert
    expect(
      results.map((result) => (result as SignInRefused).reason).toList(),
      everyElement(SignInRefusal.smsUnavailable),
    );
    expect(await accountTable.where((o) => o.phone.eq(phone)).one(), isNull);
  });
}

/// A role and a number it texts no code to.
final class _Unreached {
  final AuthClient role;
  final String phone;

  const _Unreached({required this.role, required this.phone});
}
