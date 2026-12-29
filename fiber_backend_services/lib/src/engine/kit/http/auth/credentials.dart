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
  /// `CREDENTIALS_BASIC`.
  static const int basic = 0x1901;

  /// `CREDENTIALS_BEARER`.
  static const int bearer = 0x1902;

  /// `CREDENTIALS_COOKIES`.
  static const int cookies = 0x1903;

  /// `CREDENTIALS_CROSS_SITE`.
  static const int crossSite = 0x1904;
}

/// Whether a request that would act with cookies comes from a page of
/// another site, which may not.
///
/// A request with the [method] `GET`, `HEAD` or `OPTIONS` never changes
/// state unless its [upgrade] is `websocket`; any other method, unknown
/// ones included, may. Such a request passes when its [site], the
/// `Sec-Fetch-Site` header, is `same-origin` or `none`, when it carries
/// neither [site] nor [origin] (a client that is not a browser), when its
/// [origin] is one of [trusted], or, without [site], when the [origin]
/// names its [host], the default port of the scheme left out.
///
/// ```dart
/// isCrossSite(method: 'POST', origin: 'https://evil.example', host: 'app.example.com'); // true
/// isCrossSite(method: 'POST', origin: 'https://app.example.com:443', host: 'app.example.com'); // false
/// ```
bool isCrossSite({
  required String method,
  String? site,
  String? origin,
  String? host,
  String? upgrade,
  List<String> trusted = const [],
}) => kitCall(
  op: _Op.crossSite,
  write: (arguments) => arguments
    ..text(method)
    ..optionalText(site)
    ..optionalText(origin)
    ..optionalText(host)
    ..optionalText(upgrade)
    ..texts(trusted),
).boolean();

/// The username and the password of [authorization], the value of an
/// `Authorization` header sent as `Basic <base64>`, or null when it is
/// another scheme or does not decode.
///
/// `engine-kit` reads these headers the same for every language. The value
/// is standard base64 with its padding, decoded as UTF-8 as RFC 7617
/// recommends, and only the first colon separates the username, so a
/// password may hold colons.
///
/// ```dart
/// readBasicCredentials('Basic YWRhOnA6dw==')?.password; // p:w
/// ```
BasicAuthorization? readBasicCredentials(
  String? authorization,
) {
  final answer = kitCall(
    op: _Op.basic,
    write: (arguments) => arguments.optionalText(authorization),
  );
  if (!answer.boolean()) return null;
  return BasicAuthorization(username: answer.text(), password: answer.text());
}

/// The username and the password of a `Basic` `Authorization` header, as
/// [readBasicCredentials] reads them.
///
/// ```dart
/// final credentials = readBasicCredentials(request.headers['authorization']);
/// credentials?.username; // ada
/// ```
final class BasicAuthorization {
  /// The username, everything before the first colon.
  final String username;

  /// The password, everything after the first colon, colons included.
  final String password;

  /// The [username] and its [password].
  const BasicAuthorization({required this.username, required this.password});
}

/// The bearer token a request sends, or null when it sends none.
///
/// [authorization], the `Authorization` header, comes first, as
/// `Bearer <token>`; when it uses that scheme its value is the token, an
/// empty one counting as none. A WebSocket upgrade, whose [upgrade] is
/// `websocket` in any case, may otherwise carry it in [protocols], its
/// `Sec-WebSocket-Protocol`, as the first subprotocol that starts with
/// `bearer.`; any other request is not read there.
///
/// ```dart
/// readBearerToken(authorization: 'Bearer abc'); // abc
/// readBearerToken(upgrade: 'websocket', protocols: 'scribe, bearer.xyz'); // xyz
/// ```
String? readBearerToken({
  String? authorization,
  String? upgrade,
  String? protocols,
}) => kitCall(
  op: _Op.bearer,
  write: (arguments) => arguments
    ..optionalText(authorization)
    ..optionalText(upgrade)
    ..optionalText(protocols),
).optionalText();

/// The cookies of [header], the value of a `Cookie` header, by name, in the
/// order sent, the first of two that share a name kept.
///
/// Cookies are separated by `;`, the spaces around each name and value are
/// dropped, only the first `=` separates a name, and a value in double
/// quotes loses them. A piece without a name, whose name is not a token of
/// RFC 9110, or whose value holds a control character is skipped, so a
/// forged header cannot smuggle a second cookie inside a first one.
///
/// ```dart
/// readCookies('name=ada;session=a=b; theme="dark"');
/// // {name: ada, session: a=b, theme: dark}
/// ```
Map<String, String> readCookies(String header) {
  final answer = kitCall(op: _Op.cookies, write: (arguments) => arguments.text(header));
  return {
    for (var index = answer.u32(); index > 0; index--) answer.text(): answer.text(),
  };
}
