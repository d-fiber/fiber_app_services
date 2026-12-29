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

/// The operations of `engine_kit::op` this file calls.
abstract final class _Op {
  /// `AWS_SIGN`.
  static const int awsSign = 0x0601;

  /// `AWS_PRESIGN`.
  static const int awsPresign = 0x0602;

  /// `SHA256_HEX`.
  static const int sha256Hex = 0x0603;

  /// `GOOGLE_CANONICAL_REQUEST`.
  static const int googleCanonicalRequest = 0x0604;

  /// `GOOGLE_STRING_TO_SIGN`.
  static const int googleStringToSign = 0x0605;
}

/// The keys an AWS request is signed with, which the host reads and renews.
///
/// ```dart
/// const keys = AwsKeys(accessKeyId: 'AKIDEXAMPLE', secretAccessKey: 'wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY');
/// ```
final class AwsKeys {
  /// The identifier of the key, which the credential scope names.
  final String accessKeyId;

  /// The secret of the key, which never appears in what a signature gives.
  final String secretAccessKey;

  /// The session token of temporary credentials, signed and sent with the
  /// request, or null for long-lived keys.
  final String? sessionToken;

  /// The keys [accessKeyId] and [secretAccessKey], with the [sessionToken]
  /// of temporary credentials.
  const AwsKeys({required this.accessKeyId, required this.secretAccessKey, this.sessionToken});
}

/// The Signature Version 4 of one AWS service in one region, computed by
/// the kit.
///
/// AWS refuses any call that does not carry this signature. [sign] gives
/// the headers of a call sent now, [presign] an address anyone can use
/// until it expires. The path of the address is read from
/// [Uri.pathSegments] and its query from [Uri.queryParametersAll], both
/// decoded, and the kit encodes them its own way.
///
/// ```dart
/// const signer = AwsRequestSigner(region: 'eu-west-3', service: 'sqs');
/// final headers = signer.sign(
///   method: 'POST',
///   uri: Uri.https('sqs.eu-west-3.amazonaws.com', '/'),
///   headers: {'content-type': 'application/x-amz-json-1.0'},
///   payloadHash: sha256Hex(body),
///   keys: keys,
///   at: DateTime.now(),
/// );
/// ```
final class AwsRequestSigner {
  /// The region the request is sent to, such as `eu-west-3`.
  final String region;

  /// The signing name of the service, such as `sqs` or `s3`.
  final String service;

  /// Whether each path segment is encoded twice in the canonical request.
  final bool isPathEncodedTwice;

  /// A signer for [service] in [region].
  ///
  /// [isPathEncodedTwice] follows the rule of every service but S3, which
  /// encodes each path segment once.
  const AwsRequestSigner({
    required this.region,
    required this.service,
    this.isPathEncodedTwice = true,
  });

  /// The headers that sign a request of [method] to [uri] made at [at],
  /// sorted by name.
  ///
  /// The answer holds [headers] under their names in lower case and their
  /// values trimmed, `x-amz-date`, `x-amz-security-token` for temporary
  /// [keys], and `authorization` last. The `host` header is signed as the
  /// HTTP client sends it, the host followed by the port when it is not
  /// the default one, and is not part of the answer.
  Map<String, String> sign({
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    required String payloadHash,
    required AwsKeys keys,
    required DateTime at,
  }) {
    final reader = kitCall(
      op: _Op.awsSign,
      write: (arguments) {
        _target(arguments: arguments, method: method, uri: uri);
        arguments
          ..texts(headers.keys)
          ..texts(headers.values)
          ..text(payloadHash);
        _keys(arguments: arguments, keys: keys);
        arguments.i64(_seconds(at));
      },
    );
    final names = _texts(reader);
    final values = _texts(reader);
    return {for (var i = 0; i < names.length; i++) names[i]: values[i]};
  }

  /// [uri] with the query that lets anyone holding it send [method] to it
  /// until [expires] has passed, without credentials of their own.
  ///
  /// The query of [uri] comes first, a name given twice once with its last
  /// value, then the `X-Amz-` parameters and the signature. Only `host` is
  /// signed and the payload is not, so the address works from a browser.
  ///
  /// Throws an [ArgumentError] when [expires] is not from one second to
  /// seven days, the bounds AWS accepts.
  Uri presign({
    required String method,
    required Uri uri,
    required AwsKeys keys,
    required DateTime at,
    required Duration expires,
  }) {
    final reader = kitCall(
      op: _Op.awsPresign,
      write: (arguments) {
        _target(arguments: arguments, method: method, uri: uri);
        _keys(arguments: arguments, keys: keys);
        arguments
          ..i64(_seconds(at))
          ..i64(expires.inMicroseconds);
      },
    );
    if (!reader.boolean()) throw _lifetimeRefused(expires);
    final base = Uri(
      scheme: uri.scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: uri.path,
    );
    return Uri.parse('$base?${reader.text()}');
  }

  /// Writes this signer and the request of [method] to [uri].
  void _target({required KitWriter arguments, required String method, required Uri uri}) {
    final names = <String>[];
    final values = <String>[];
    for (final MapEntry(:key, :value) in uri.queryParametersAll.entries) {
      for (final item in value) {
        names.add(key);
        values.add(item);
      }
    }
    arguments
      ..text(region)
      ..text(service)
      ..u8(isPathEncodedTwice ? 1 : 0)
      ..text(method)
      ..text(uri.scheme)
      ..text(uri.host)
      ..u32(uri.hasPort ? uri.port : 0)
      ..texts(uri.pathSegments)
      ..texts(names)
      ..texts(values);
  }

  /// Writes [keys].
  static void _keys({required KitWriter arguments, required AwsKeys keys}) => arguments
    ..text(keys.accessKeyId)
    ..text(keys.secretAccessKey)
    ..optionalText(keys.sessionToken);
}

/// The SHA-256 of [bytes] in lower-case hexadecimal, the payload hash a
/// signature covers.
///
/// It blocks the calling isolate for as long as the hash takes, about half
/// a millisecond a mebibyte.
///
/// ```dart
/// sha256Hex(utf8.encode('abc'));
/// // 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad'
/// ```
String sha256Hex(List<int> bytes) => kitCall(op: _Op.sha256Hex, write: (arguments) => arguments.bytes(bytes)).text();

/// The canonical request of a V4 signed address of Cloud Storage: its path,
/// its query before the signature, and the text whose hash is signed.
final class GoogleUrlRequest {
  /// The encoded path, `/<bucket>/<object>`.
  final String path;

  /// The query, without the signature.
  final String query;

  /// The canonical request, as hashed into the string to sign.
  final String text;

  /// A request of [path] and [query], whose canonical form is [text].
  const GoogleUrlRequest({required this.path, required this.query, required this.text});
}

/// The canonical request of a GET of [object] in [bucket] by the service
/// account [email], made at [at] and valid for [expires].
///
/// Each segment of [object] between slashes is encoded; [bucket] is
/// written as given. The signature itself is an RSA-SHA256 of
/// [googleStringToSign] by the account, which IAM computes, since the key
/// never leaves Google.
///
/// Throws an [ArgumentError] when [expires] is not from one second to
/// seven days, the bounds Cloud Storage accepts.
///
/// ```dart
/// final request = googleUrlRequest(
///   bucket: 'fiber-files',
///   object: 'avatars/42.png',
///   email: 'files@project.iam.gserviceaccount.com',
///   at: DateTime.now(),
///   expires: const Duration(minutes: 15),
/// );
/// request.path; // '/fiber-files/avatars/42.png'
/// ```
GoogleUrlRequest googleUrlRequest({
  required String bucket,
  required String object,
  required String email,
  required DateTime at,
  required Duration expires,
}) {
  final reader = kitCall(
    op: _Op.googleCanonicalRequest,
    write: (arguments) => arguments
      ..text(bucket)
      ..text(object)
      ..text(email)
      ..i64(_seconds(at))
      ..i64(expires.inMicroseconds),
  );
  if (!reader.boolean()) throw _lifetimeRefused(expires);
  return GoogleUrlRequest(path: reader.text(), query: reader.text(), text: reader.text());
}

/// The string a service account signs for the canonical request [text],
/// made at [at]: the algorithm, the time, the scope and the SHA-256 of
/// [text], one a line.
String googleStringToSign(String text, DateTime at) => kitCall(
  op: _Op.googleStringToSign,
  write: (arguments) => arguments
    ..text(text)
    ..i64(_seconds(at)),
).text();

/// The whole seconds from the epoch to [at], rounded down, so that a
/// moment before 1970 falls in the second it belongs to.
int _seconds(DateTime at) {
  final micros = at.microsecondsSinceEpoch;
  return (micros - micros % 1000000) ~/ 1000000;
}

/// The texts of a list the kit wrote, its count then each text.
List<String> _texts(KitReader reader) => List.generate(reader.u32(), (_) => reader.text());

/// The error of a presigned address whose lifetime [expires] is under one
/// second or over seven days.
ArgumentError _lifetimeRefused(Duration expires) =>
    ArgumentError.value(expires, 'expires', 'must be from 1 s to 7 days');
