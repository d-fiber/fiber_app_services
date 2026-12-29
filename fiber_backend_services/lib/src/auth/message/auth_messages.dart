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

import 'package:fiber_backend_services/src/auth/auth_client.dart';
import 'package:fiber_backend_services/src/auth/message/mail/auth_mail.dart';
import 'package:fiber_backend_services/src/auth/message/mail/auth_notice.dart';
import 'package:fiber_backend_services/src/auth/message/sms/auth_sms.dart';
import 'package:fiber_backend_services/src/auth/tables/gen/database.dart';
import 'package:fiber_backend_services/src/auth/token/token_purpose.dart';
import 'package:fiber_backend_services/src/engine/kit.dart' as kit;
import 'package:fiber_backend_services/src/sms/sms_capability.dart';
import 'package:fiber_backend_services/src/smtp/address/mail_address.dart';
import 'package:fiber_backend_services/src/smtp/smtp_capability.dart';
import 'package:fiber_backend_services/src/types/scope/request_scope.dart';

/// The messages `auth` sends: the emails that carry a code or a link, the
/// SMS that carry a code, and the notices to the owner of an account.
///
/// Every flow that reaches a person goes through here, so the template of
/// the role, the link to the page of the application, the line that binds
/// an SMS code to its site and the address and user agent of a notice are
/// decided in one place. It sends nothing when the mail or the SMS are
/// closed, and says so to the flows that can do without, through
/// [canSend] and [isSmsAllowed].
///
/// `AuthRuntime.messages` holds the one of the settings `auth` was initialized with
/// with.
///
/// ```dart
/// final messages = AuthMessages(Uri.parse('https://app.example.com'));
/// await messages.send(role, TokenPurpose.passwordReset, email: 'ada@example.com', secret: link);
/// ```
final class AuthMessages {
  /// The address of the application whose pages spend the links.
  final Uri? appUrl;

  /// The messages of an application served at [appUrl], or null when it
  /// has no address, in which case no link is sent.
  const AuthMessages(this.appUrl);

  /// Whether an email of [purpose] can reach the owner of an address: the
  /// mail is open, and a link has the address of the application.
  bool canSend(TokenPurpose purpose) => SmtpCapability.isSending && (purpose.linkPage == null || appUrl != null);

  /// Sends [email], in [role], the email of [purpose] carrying [secret],
  /// about [accountId] once the account exists, and answers whether it was
  /// sent.
  ///
  /// Nothing is sent, and it answers false, when [canSend] refuses. The
  /// email goes through the template the role gives for [purpose], and
  /// through the queue of the mail.
  Future<bool> send({
    required AuthClient role,
    required TokenPurpose purpose,
    required String email,
    required String secret,
    AccountId? accountId,
  }) async {
    if (!canSend(purpose)) return false;
    await role
        .emailOf(purpose)
        .send(
          AuthMail(
            purpose: purpose,
            accountId: accountId,
            role: role.name,
            email: email,
            secret: secret,
            link: _linkOf(purpose: purpose, secret: secret),
          ),
          to: MailAddress(email: email),
        );
    return true;
  }

  /// Whether an SMS can carry a code now: the SMS are initialized, or a test
  /// called `SmsCapability.fake`.
  bool get isSmsAllowed => SmsCapability.isSending;

  /// Sends [phone], in [role], the code [secret] of [purpose] by SMS, about
  /// [accountId] once the account exists.
  ///
  /// The words are the role's; the line `@<host> #<code>` ends them when
  /// the application has an address, so a phone offers the code to that
  /// site only.
  Future<void> sendSms({
    required AuthClient role,
    required TokenPurpose purpose,
    required String phone,
    required String secret,
    AccountId? accountId,
  }) async {
    final words = role.smsTextOf(
      AuthSms(
        purpose: purpose,
        role: role.name,
        phone: phone,
        secret: secret,
        accountId: accountId,
      ),
    );
    final host = appUrl?.host;
    await SmsCapability.send(
      to: phone,
      text: host == null || host.isEmpty ? words : '$words\n\n@$host #$secret',
    );
  }

  /// Sends the owner of [account], of [role], the notice of [kind], with
  /// the address and the user agent of the request in progress, and answers
  /// whether it was sent: false when the role muted the kind, the mail is
  /// closed or the account has no email.
  Future<bool> notify({required AuthClient role, required Account account, required AuthNoticeKind kind}) async {
    final email = account.email;
    if (email == null || !SmtpCapability.isSending || !role.sendsNotice(kind)) return false;
    final scope = RequestScope.current;
    await role
        .noticeOf(kind)
        .send(
          AuthNotice(
            kind: kind,
            accountId: account.id,
            role: role.name,
            email: email,
            ip: scope?.ip,
            userAgent: scope?.userAgent,
          ),
          to: MailAddress(email: email),
        );
    return true;
  }

  /// The page of the application that spends [secret] for [purpose], or
  /// null for a code or without an address.
  Uri? _linkOf({required TokenPurpose purpose, required String secret}) {
    final base = appUrl;
    if (base == null) return null;
    final link = kit.authLink(purpose: purpose.name, basePath: base.path, secret: secret);
    return link == null ? null : base.replace(path: link.path, fragment: link.fragment);
  }
}
