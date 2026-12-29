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
import 'package:fiber_backend_services/src/engine/services/call/mailbox.dart';
import 'package:fiber_backend_services/src/engine/services/clients/http/cloud_http_client.dart';
import 'package:meta/meta.dart';

/// The operations of `engine_services` this file calls.
abstract final class _Op {
  /// `AWS_CHAIN`.
  static const int awsChain = 0x10B0;

  /// `AWS_API`.
  static const int awsApi = 0x10B1;

  /// `AWS_CREDENTIALS`.
  static const int awsCredentials = 0x10B2;

  /// `AWS_SEND`.
  static const int awsSend = 0x10B3;

  /// `GOOGLE_ACCOUNT`.
  static const int googleAccount = 0x10B4;

  /// `GOOGLE_TOKEN`.
  static const int googleToken = 0x10B5;

  /// `GOOGLE_EMAIL`.
  static const int googleEmail = 0x10B6;

  /// `GOOGLE_API`.
  static const int googleApi = 0x10B7;

  /// `GOOGLE_SEND`.
  static const int googleSend = 0x10B8;
}

/// A configuration a signed call needs and the environment does not hold:
/// [variables] names what to set.
final class CloudConfigurationMissing implements Exception {
  /// The variables to set, such as `AWS_ACCESS_KEY_ID`.
  final String variables;

  /// The missing configuration of [variables].
  const CloudConfigurationMissing(this.variables);

  @override
  String toString() => 'CloudConfigurationMissing: $variables is not set';
}

/// A variable whose value a signed call refuses, such as an address of the
/// credentials endpoint that would carry its token off the machine.
final class CloudConfigurationInvalid implements Exception {
  /// The variable.
  final String variable;

  /// What it should hold.
  final String expected;

  /// The refusal of [variable], which should hold [expected].
  const CloudConfigurationInvalid({required this.variable, required this.expected});

  @override
  String toString() => 'CloudConfigurationInvalid: $variable should be $expected';
}

/// A set of AWS credentials and when it expires, null when it does not.
///
/// ```dart
/// final set = await chain.current(DateTime.now().toUtc());
/// set.expiration; // 2026-12-23 12:00:00.000Z, or null for keys of the environment
/// ```
final class AwsCredentialSet {
  /// The access key id.
  final String accessKeyId;

  /// The secret access key.
  final String secretAccessKey;

  /// The session token of temporary credentials, or null.
  final String? sessionToken;

  /// When the credentials expire, or null when they do not.
  final DateTime? expiration;

  /// The credentials of [accessKeyId] and [secretAccessKey], with the
  /// [sessionToken] of temporary ones, valid until [expiration].
  const AwsCredentialSet({
    required this.accessKeyId,
    required this.secretAccessKey,
    required this.sessionToken,
    required this.expiration,
  });
}

/// The AWS credentials of the process, run in Rust by
/// `fiber_scribe_core/services`: `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`,
/// with `AWS_SESSION_TOKEN`, or the credentials endpoint of the container
/// (`AWS_CONTAINER_CREDENTIALS_RELATIVE_URI` or `_FULL_URI`, with its
/// authorization token), renewed five minutes before they expire.
///
/// The host gives the time of each ask, so that its tests drive the clock.
///
/// ```dart
/// final chain = AwsCredentialChainHandle(variables: Platform.environment, client: http);
/// final credentials = await chain.current(DateTime.now());
/// ```
final class AwsCredentialChainHandle {
  /// The variables the chain reads.
  static const _variables = [
    'AWS_ACCESS_KEY_ID',
    'AWS_SECRET_ACCESS_KEY',
    'AWS_SESSION_TOKEN',
    'AWS_CONTAINER_CREDENTIALS_RELATIVE_URI',
    'AWS_CONTAINER_CREDENTIALS_FULL_URI',
    'AWS_CONTAINER_AUTHORIZATION_TOKEN',
    'AWS_CONTAINER_AUTHORIZATION_TOKEN_FILE',
  ];

  /// The number of the chain in Rust.
  final int _handle;

  /// The chain over [variables], calling the endpoint through [client].
  AwsCredentialChainHandle({
    required Map<String, String> variables,
    required CloudHttpClient client,
  }) : _handle = kitCall(
         op: _Op.awsChain,
         write: (arguments) {
           final read = {
             for (final name in _variables)
               if (variables[name] case final value?) name: value,
           };
           arguments
             ..u64(client.handle)
             ..u32(read.length);
           for (final MapEntry(:key, :value) in read.entries) {
             arguments
               ..text(key)
               ..text(value);
           }
         },
       ).u64() {
    kitHandles.attach(this, _handle);
  }

  /// Valid credentials at [now], renewed when they are about to expire.
  ///
  /// Throws a [CloudConfigurationMissing] when no source holds any, a
  /// [CloudConfigurationInvalid] for an endpoint address that would carry
  /// the token elsewhere, and a [CloudHttpFailure] when the endpoint does
  /// not answer.
  Future<AwsCredentialSet> current(DateTime now) async {
    final answer = await ServiceMailbox.call(
      _Op.awsCredentials,
      (arguments) => arguments
        ..u64(_handle)
        ..i64(now.millisecondsSinceEpoch),
    );
    return _read(
      answer: answer,
      read: (answer) {
        final accessKeyId = answer.text();
        final secretAccessKey = answer.text();
        final sessionToken = answer.optionalText();
        final expiration = answer.boolean() ? DateTime.fromMillisecondsSinceEpoch(answer.i64(), isUtc: true) : null;
        return AwsCredentialSet(
          accessKeyId: accessKeyId,
          secretAccessKey: secretAccessKey,
          sessionToken: sessionToken,
          expiration: expiration,
        );
      },
    );
  }
}

/// A service of AWS reached with signed calls, run in Rust: each call
/// signed with SigV4 by the credentials of a chain and sent by a client.
///
/// S3 encodes each path segment once and signs the hash of the body in
/// `x-amz-content-sha256`; every other service encodes them twice.
///
/// ```dart
/// final sqs = AwsSignedApi(chain: chain, client: http, region: 'eu-west-3', service: 'sqs');
/// final answer = await sqs.send('POST', endpoint, now: DateTime.now(), body: body);
/// ```
final class AwsSignedApi {
  /// The number of the API in Rust.
  final int _handle;

  /// The service [service] of [region], its credentials from [chain], its
  /// calls through [client].
  AwsSignedApi({
    required AwsCredentialChainHandle chain,
    required CloudHttpClient client,
    required String region,
    required String service,
    bool isS3 = false,
  }) : _handle = kitCall(
         op: _Op.awsApi,
         write: (arguments) => arguments
           ..u64(chain._handle)
           ..u64(client.handle)
           ..text(region)
           ..text(service)
           ..u8(isS3 ? 1 : 0),
       ).u64() {
    kitHandles.attach(this, _handle);
  }

  /// The number of the API in Rust, which the object store of S3 names it
  /// by.
  @internal
  int get handle => _handle;

  /// The answer of [method] on [uri], signed at [now], its body hashed
  /// unless [payloadHash] gives the hash its caller computed; [unsigned]
  /// go on the call after the signature, such as the `traceparent` of the
  /// request, and [isPolling] sends it through the connections of the calls
  /// that wait on purpose.
  ///
  /// Throws as [AwsCredentialChainHandle.current] and
  /// [CloudHttpClient.send] do.
  Future<CloudHttpAnswer> send({
    required String method,
    required Uri uri,
    required DateTime now,
    Map<String, String> headers = const {},
    List<int>? body,
    Duration? timeout,
    int? maxBytes,
    String? payloadHash,
    Map<String, String> unsigned = const {},
    bool isPolling = false,
  }) async {
    final answer = await ServiceMailbox.call(_Op.awsSend, (arguments) {
      arguments
        ..u64(_handle)
        ..i64(now.millisecondsSinceEpoch)
        ..optionalText(payloadHash)
        ..u32(unsigned.length);
      for (final MapEntry(:key, :value) in unsigned.entries) {
        arguments
          ..text(key)
          ..text(value);
      }
      writeCloudCall(
        arguments: arguments,
        method: method,
        uri: uri,
        headers: headers,
        body: body,
        timeout: timeout,
        maxBytes: maxBytes,
        isPolling: isPolling,
      );
    });
    return readCloudAnswer(answer: answer, otherFailure: _configuration);
  }
}

/// The service account of the machine, read from its metadata server and
/// run in Rust: its token, renewed a minute before it expires,
/// and its address, read once.
///
/// ```dart
/// final account = GoogleMetadataAccount(client: http, host: 'metadata.google.internal');
/// final token = await account.token(DateTime.now());
/// ```
final class GoogleMetadataAccount {
  /// The number of the account in Rust.
  final int _handle;

  /// The account of the metadata server at [host], called through
  /// [client].
  GoogleMetadataAccount({required CloudHttpClient client, required String host})
    : _handle = kitCall(
        op: _Op.googleAccount,
        write: (arguments) => arguments
          ..u64(client.handle)
          ..text(host),
      ).u64() {
    kitHandles.attach(this, _handle);
  }

  /// A valid token at [now].
  ///
  /// Throws a [CloudHttpFailure] when the metadata server does not give
  /// one.
  Future<String> token(DateTime now) async {
    final answer = await ServiceMailbox.call(
      _Op.googleToken,
      (arguments) => arguments
        ..u64(_handle)
        ..i64(now.millisecondsSinceEpoch),
    );
    return _read(answer: answer, read: (answer) => answer.text());
  }

  /// The address of the account.
  ///
  /// Throws a [CloudHttpFailure] when the metadata server does not give
  /// it; the next call asks again.
  Future<String> email() async {
    final answer = await ServiceMailbox.call(
      _Op.googleEmail,
      (arguments) => arguments.u64(_handle),
    );
    return _read(answer: answer, read: (answer) => answer.text());
  }
}

/// An API of Google reached with the token of a service account, or an
/// emulator reached without one, run in Rust.
///
/// ```dart
/// final storage = GoogleSignedApi(client: http, account: account);
/// final answer = await storage.send('GET', uri, now: DateTime.now());
/// ```
final class GoogleSignedApi {
  /// The number of the API in Rust.
  final int _handle;

  /// The API whose calls carry the token of [account], through [client].
  GoogleSignedApi({required CloudHttpClient client, required GoogleMetadataAccount? account})
    : _handle = kitCall(
        op: _Op.googleApi,
        write: (arguments) {
          arguments
            ..u64(client.handle)
            ..u8(account == null ? 0 : 1);
          if (account != null) arguments.u64(account._handle);
        },
      ).u64() {
    kitHandles.attach(this, _handle);
  }

  /// The number of the API in Rust, which the object store of Cloud
  /// Storage names it by.
  @internal
  int get handle => _handle;

  /// The answer of [method] on [uri], with [headers], [contentType] and the
  /// token of the account at [now].
  ///
  /// Throws as [GoogleMetadataAccount.token] and [CloudHttpClient.send] do.
  Future<CloudHttpAnswer> send({
    required String method,
    required Uri uri,
    required DateTime now,
    Map<String, String> headers = const {},
    String? contentType,
    List<int>? body,
    int? maxBytes,
  }) async {
    final answer = await ServiceMailbox.call(_Op.googleSend, (
      arguments,
    ) {
      arguments
        ..u64(_handle)
        ..i64(now.millisecondsSinceEpoch)
        ..optionalText(contentType);
      writeCloudCall(
        arguments: arguments,
        method: method,
        uri: uri,
        headers: headers,
        body: body,
        timeout: null,
        maxBytes: maxBytes,
        isPolling: false,
      );
    });
    return readCloudAnswer(answer: answer, otherFailure: _configuration);
  }
}

/// The value [read] reads from [answer] behind a 0, or the failure it
/// names.
T _read<T>({required KitReader answer, required T Function(KitReader answer) read}) {
  final code = answer.u8();
  if (code == 0) {
    final value = read(answer);
    answer.end();
    return value;
  }
  switch (code) {
    case 1:
      throw CloudHttpRefused(answer.u32(), answer.text());
    case 2:
      throw CloudHttpUnavailable(answer.text());
    case 4:
      throw CloudHttpTimedOut(answer.text());
    case 3:
      throw StateError(answer.text());
    default:
      throw _configuration(code, answer);
  }
}

/// The failure of configuration of [code] that [answer] names.
Exception _configuration(int code, KitReader answer) => code == 5
    ? CloudConfigurationMissing(answer.text())
    : CloudConfigurationInvalid(variable: answer.text(), expected: answer.text());
