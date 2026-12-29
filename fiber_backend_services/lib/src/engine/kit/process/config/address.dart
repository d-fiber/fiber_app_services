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

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';
import 'package:fiber_backend_services/src/engine/kit/process/config/address_refusal.dart';
import 'package:fiber_backend_services/src/engine/services/clients/postgres/postgres.dart' show PostgresEncryption;
import 'package:fiber_backend_services/src/engine/services/clients/valkey/valkey_url.dart';

/// The operations of `engine_kit::op` this file calls.
abstract final class _Op {
  /// `ADDRESS_DATABASE`.
  static const int database = 0x0D01;

  /// `ADDRESS_MAIL`.
  static const int mail = 0x0D02;

  /// `ADDRESS_SMS`.
  static const int sms = 0x0D03;

  /// `ADDRESS_QUEUE`.
  static const int queue = 0x0D04;

  /// `ADDRESS_BUCKET`.
  static const int bucket = 0x0D05;

  /// `ADDRESS_DATABASES`.
  static const int databases = 0x0D06;
}

/// The settings the kit reads in an address, by the operation [op] whose
/// arguments [write] writes.
///
/// Throws an [AddressRefusal] when the kit refuses the address.
Map<String, Object?> _read({required int op, required void Function(KitWriter) write}) {
  final answer = kitCall(op: op, write: write);
  return switch (answer.u8()) {
    0 => jsonDecode(answer.text()) as Map<String, Object?>,
    final kind => throw AddressRefusal.read(answer: answer, kind: kind),
  };
}

/// A host of a database address.
final class DatabaseHost {
  /// The host name or address, an IPv6 address without brackets, or the
  /// path of a Unix socket, `<dir>/.s.PGSQL.<port>`.
  final String name;

  /// The port, 1 to 65535.
  final int port;

  /// Whether [name] is the path of a Unix socket.
  final bool isSocket;

  /// A host of [name] on [port], a Unix socket when [isSocket].
  const DatabaseHost({required this.name, required this.port, required this.isSocket});
}

/// The settings of a database address, `DATABASE_URL` or one of its
/// siblings, as the kit reads them.
final class DatabaseAddress {
  /// The hosts in the order connections try them, never empty.
  final List<DatabaseHost> hosts;

  /// The name of the database.
  final String database;

  /// The user that connects, or null when the address names none.
  final String? user;

  /// The password of [user], or null.
  final String? password;

  /// The TLS mode, `disable`, `require` or `verify-full`.
  final String sslMode;

  /// How each connection is protected, the TLS mode of [sslMode] as a pool
  /// takes it.
  final PostgresEncryption encryption;

  /// The kind of session a connection needs, a `target_session_attrs` of
  /// libpq such as `read-write`.
  final String targetSession;

  /// The connections one pool holds, once `pool` is divided among the
  /// isolates that share it.
  final int pool;

  /// The longest a query may run, 100 ms to 10 minutes.
  final Duration queryTimeout;

  /// The longest a statement waits for a lock, 100 ms to 10 minutes.
  final Duration lockTimeout;

  /// The longest a transaction may wait between two statements, one second
  /// to one hour.
  final Duration idleTransactionTimeout;

  /// The longest a connection may take to open, 100 ms to 2 minutes.
  final Duration connectTimeout;

  /// The duration past which a statement is a slow query.
  final Duration slowQuery;

  /// The schema every connection works in, or null for the default.
  final String? schema;

  /// Whether the address is a pooler in transaction mode.
  final bool isTransactionPooler;

  /// The statement that sets up a session when its connection opens: the
  /// timeouts, the time zone UTC and the schema; null behind a
  /// transaction pooler, where a setting would leak to the next client.
  final String? onOpen;

  /// The settings each transaction sets locally behind a transaction
  /// pooler, in order, and none otherwise.
  final List<DatabaseSetting> localSettings;

  /// The hosts as a log line names them, `db1:5432, db2:5432`.
  final String hostsLabel;

  /// The `application_name` Postgres shows for the connections, set by
  /// [readDatabaseAddresses] and null from [readDatabaseAddress].
  final String? application;

  /// The settings [json] holds.
  DatabaseAddress._(Map<String, Object?> json)
    : hosts = List.unmodifiable(
        (json['hosts']! as List).cast<Map<String, Object?>>().map(
          (host) => DatabaseHost(
            name: host['host']! as String,
            port: host['port']! as int,
            isSocket: host['socket']! as bool,
          ),
        ),
      ),
      database = json['database']! as String,
      user = json['user'] as String?,
      password = json['password'] as String?,
      sslMode = json['sslmode']! as String,
      encryption = PostgresEncryption.values[json['encryption']! as int],
      targetSession = json['target']! as String,
      pool = json['pool']! as int,
      queryTimeout = _milliseconds(json['query_timeout_ms']),
      lockTimeout = _milliseconds(json['lock_timeout_ms']),
      idleTransactionTimeout = _milliseconds(
        json['idle_transaction_timeout_ms'],
      ),
      connectTimeout = _milliseconds(json['connect_timeout_ms']),
      slowQuery = _milliseconds(json['slow_query_ms']),
      schema = json['schema'] as String?,
      isTransactionPooler = json['transaction_pooler']! as bool,
      onOpen = json['on_open'] as String?,
      localSettings = _settings(json['local_settings']),
      hostsLabel = json['hosts_label']! as String,
      application = json['application'] as String?;

  /// The settings [value] lists, each a name and a value.
  static List<DatabaseSetting> _settings(Object? value) => List.unmodifiable(
    (value! as List).cast<List<Object?>>().map(
      (pair) => DatabaseSetting(name: pair[0]! as String, value: pair[1]! as String),
    ),
  );

  /// The duration of [value] milliseconds.
  static Duration _milliseconds(Object? value) => Duration(milliseconds: value! as int);
}

/// A setting of a database session, its [name] and its [value], as
/// `SET LOCAL` writes it.
///
/// ```dart
/// const DatabaseSetting(name: 'TimeZone', value: 'UTC');
/// ```
final class DatabaseSetting {
  /// The name of the setting, such as `statement_timeout`.
  final String name;

  /// Its value, such as `30000`.
  final String value;

  /// The setting [name] set to [value].
  const DatabaseSetting({required this.name, required this.value});
}

/// The settings of the database address [raw], read from [variable].
///
/// [isCertificateAuthority] says whether `DATABASE_CA_CERT` is set, which
/// only `sslmode=verify-full` honours, and [sharedBy] how many isolates of
/// the process each open a pool on the address, among which `pool` is
/// divided, rounded up and two at least each.
///
/// Throws an [AddressRefusal] naming [variable], or `DATABASE_CA_CERT`.
///
/// ```dart
/// final address = readDatabaseAddress(
///   'postgres://app:pw@db:5432/main?pool=20',
///   sharedBy: 8,
/// );
/// address.pool; // 3
/// ```
DatabaseAddress readDatabaseAddress(
  String raw, {
  String variable = 'DATABASE_URL',
  bool isCertificateAuthority = false,
  int sharedBy = 1,
}) => DatabaseAddress._(
  _read(
    op: _Op.database,
    write: (arguments) => arguments
      ..text(raw)
      ..text(variable)
      ..u8(isCertificateAuthority ? 1 : 0)
      ..u32(sharedBy),
  ),
);

/// The database addresses of a project, as [readDatabaseAddresses] reads
/// them together.
final class DatabaseAddresses {
  /// The settings of `DATABASE_URL`.
  final DatabaseAddress main;

  /// The settings of `DATABASE_DIRECT_URL`, read only behind a pooler in
  /// transaction mode.
  final DatabaseAddress? direct;

  /// The settings of `DATABASE_READ_URL`, or null without a replica.
  final DatabaseAddress? replica;

  /// The addresses [main], [direct] and [replica].
  const DatabaseAddresses._({required this.main, required this.direct, required this.replica});
}

/// The settings of `DATABASE_URL` in [main], `DATABASE_DIRECT_URL` in
/// [direct] and `DATABASE_READ_URL` in [read], with the rule that ties
/// them: a main address behind a pooler in transaction mode needs a direct
/// address that names Postgres itself. A [direct] or [read] that is null
/// or empty is not set.
///
/// [isCertificateAuthority] and [sharedBy] apply to each address as
/// [readDatabaseAddress] reads them.
///
/// Throws the [AddressRefusal] of the first address refused, the main one,
/// then the direct one, then the replica.
///
/// ```dart
/// final addresses = readDatabaseAddresses(
///   'postgres://app:pw@pooler:6432/app?pooler=transaction',
///   direct: 'postgres://app:pw@db:5432/app',
/// );
/// addresses.direct?.application; // backend-direct
/// ```
DatabaseAddresses readDatabaseAddresses(
  String main, {
  String? direct,
  String? read,
  bool isCertificateAuthority = false,
  int sharedBy = 1,
}) {
  final answer = kitCall(
    op: _Op.databases,
    write: (arguments) => arguments
      ..text(main)
      ..optionalText(direct)
      ..optionalText(read)
      ..u8(isCertificateAuthority ? 1 : 0)
      ..u32(sharedBy),
  );
  final kind = answer.u8();
  if (kind != 0) throw AddressRefusal.read(answer: answer, kind: kind);
  DatabaseAddress? optional(String? json) =>
      json == null ? null : DatabaseAddress._(jsonDecode(json) as Map<String, Object?>);
  return DatabaseAddresses._(
    main: DatabaseAddress._(jsonDecode(answer.text()) as Map<String, Object?>),
    direct: optional(answer.optionalText()),
    replica: optional(answer.optionalText()),
  );
}

/// How an SMTP connection is protected, read from the scheme of `MAIL_URL`
/// and its `tls` parameter.
///
/// Each case carries what the connection does with it: the port it uses
/// when the address names none, and when TLS starts, so that the session
/// asks the case instead of comparing it.
///
/// ```dart
/// SmtpSecurity.implicitTls.defaultPort; // 465
/// SmtpSecurity.startTls.isStartTlsUpgraded; // true
/// ```
enum SmtpSecurity {
  /// TLS from the first byte, on port 465 by default.
  implicitTls(defaultPort: 465, isTlsFromStart: true),

  /// Plain at first, then TLS through `STARTTLS`, which must be offered; on
  /// port 587 by default.
  startTls(defaultPort: 587, isStartTlsUpgraded: true),

  /// Plain all the way, refused for any host but this machine or a name
  /// without a dot, such as a service of a compose file; on port 587 by
  /// default.
  none(defaultPort: 587);

  /// The port of the server when the address names none.
  final int defaultPort;

  /// Whether the connection speaks TLS from its first byte.
  final bool isTlsFromStart;

  /// Whether the connection turns to TLS through `STARTTLS` after the
  /// greeting, and gives up when the server does not offer it.
  final bool isStartTlsUpgraded;

  /// A security on [defaultPort], in TLS from the first byte when
  /// [isTlsFromStart], turned to TLS after the greeting when
  /// [isStartTlsUpgraded].
  const SmtpSecurity({
    required this.defaultPort,
    this.isTlsFromStart = false,
    this.isStartTlsUpgraded = false,
  });
}

/// The settings of the SMTP address of `MAIL_URL`.
final class MailAddress {
  /// The host name or address of the server, an IPv6 address without
  /// brackets.
  final String host;

  /// The port, 465 or 587 unless the address gives one.
  final int port;

  /// How the connection is protected, without TLS only for a server on
  /// this machine.
  final SmtpSecurity security;

  /// The user to authenticate as, or null to send without authenticating.
  final String? user;

  /// The password of [user], always null without a user.
  final String? password;

  /// The settings [json] holds.
  MailAddress._(Map<String, Object?> json)
    : host = json['host']! as String,
      port = json['port']! as int,
      security = switch (json['security']) {
        'implicit-tls' => SmtpSecurity.implicitTls,
        'none' => SmtpSecurity.none,
        _ => SmtpSecurity.startTls,
      },
      user = json['user'] as String?,
      password = json['password'] as String?;
}

/// The settings of the SMTP address [raw], `smtp://` or `smtps://`.
///
/// Throws an [AddressRefusal] naming `MAIL_URL`.
///
/// ```dart
/// readMailAddress('smtp://user:p%40ss@smtp.example.com').port; // 587
/// ```
MailAddress readMailAddress(String raw) =>
    MailAddress._(_read(op: _Op.mail, write: (arguments) => arguments.text(raw)));

/// The provider of SMS an address of `SMS_URL` names, with its settings.
sealed class SmsAddress {
  /// The address the driver calls, or null for the provider's own.
  final Uri? endpoint;

  /// The settings of a provider called at [endpoint].
  const SmsAddress(this.endpoint);

  /// The settings [json] holds, by its `kind`.
  static SmsAddress _fromJson(Map<String, Object?> json) {
    final endpoint = switch (json['endpoint']) {
      final String text => Uri.parse(text),
      _ => null,
    };
    String text(String name) => json[name]! as String;
    String? optional(String name) => json[name] as String?;
    return switch (json['kind']) {
      'twilio' => TwilioAddress._(
        account: text('account'),
        user: text('user'),
        secret: text('secret'),
        from: optional('from'),
        messagingService: optional('messaging_service'),
        endpoint: endpoint,
      ),
      'sns' => SnsAddress._(
        region: text('region'),
        accessKey: optional('access_key'),
        secretKey: optional('secret_key'),
        senderId: optional('sender_id'),
        origination: optional('origination'),
        endpoint: endpoint,
      ),
      'vonage' => VonageAddress._(
        key: text('key'),
        secret: text('secret'),
        from: text('from'),
        endpoint: endpoint,
      ),
      'brevo' => BrevoAddress._(
        key: text('key'),
        sender: text('sender'),
        endpoint: endpoint,
      ),
      _ => OvhAddress._(
        applicationKey: text('application_key'),
        applicationSecret: text('application_secret'),
        consumer: text('consumer'),
        service: text('service'),
        sender: text('sender'),
        endpoint: endpoint!,
      ),
    };
  }
}

/// Twilio, reached with an API key.
final class TwilioAddress extends SmsAddress {
  /// The account the messages are sent from, `AC...`.
  final String account;

  /// The API key, `SK...`, or the account itself.
  final String user;

  /// The secret of [user].
  final String secret;

  /// The number in the form E.164 or the name messages come from, or null
  /// when [messagingService] is given instead.
  final String? from;

  /// The messaging service, `MG...`, or null when [from] is given.
  final String? messagingService;

  /// The settings of Twilio.
  const TwilioAddress._({
    required this.account,
    required this.user,
    required this.secret,
    required this.from,
    required this.messagingService,
    required Uri? endpoint,
  }) : super(endpoint);
}

/// Amazon SNS.
final class SnsAddress extends SmsAddress {
  /// The region, such as `eu-west-3`.
  final String region;

  /// The access key, or null to use the role of the container.
  final String? accessKey;

  /// The secret of [accessKey], null exactly when it is.
  final String? secretKey;

  /// The sender name, 3 to 11 letters, digits or dashes, or null.
  final String? senderId;

  /// The number messages come from, in the form E.164, or null.
  final String? origination;

  /// The settings of SNS.
  const SnsAddress._({
    required this.region,
    required this.accessKey,
    required this.secretKey,
    required this.senderId,
    required this.origination,
    required Uri? endpoint,
  }) : super(endpoint);
}

/// Vonage.
final class VonageAddress extends SmsAddress {
  /// The API key.
  final String key;

  /// The secret of [key].
  final String secret;

  /// The number in the form E.164 or the name messages come from.
  final String from;

  /// The settings of Vonage.
  const VonageAddress._({
    required this.key,
    required this.secret,
    required this.from,
    required Uri? endpoint,
  }) : super(endpoint);
}

/// Brevo.
final class BrevoAddress extends SmsAddress {
  /// The API key.
  final String key;

  /// The name messages come from.
  final String sender;

  /// The settings of Brevo.
  const BrevoAddress._({
    required this.key,
    required this.sender,
    required Uri? endpoint,
  }) : super(endpoint);
}

/// OVHcloud, whose endpoint is always given, `https://eu.api.ovh.com`
/// unless the address names another.
final class OvhAddress extends SmsAddress {
  /// The application key.
  final String applicationKey;

  /// The application secret.
  final String applicationSecret;

  /// The consumer key.
  final String consumer;

  /// The SMS service, such as `sms-ab12345-1`.
  final String service;

  /// The name messages come from.
  final String sender;

  /// The settings of OVHcloud.
  const OvhAddress._({
    required this.applicationKey,
    required this.applicationSecret,
    required this.consumer,
    required this.service,
    required this.sender,
    required Uri endpoint,
  }) : super(endpoint);
}

/// The settings of the SMS address [raw], whose scheme names the
/// provider: `twilio`, `sns`, `vonage`, `brevo` or `ovh`.
///
/// Throws an [AddressRefusal] naming `SMS_URL`.
///
/// ```dart
/// final address = readSmsAddress('sns://eu-west-3?sender_id=Scribe');
/// (address as SnsAddress).senderId; // Scribe
/// ```
SmsAddress readSmsAddress(String raw) =>
    SmsAddress._fromJson(_read(op: _Op.sms, write: (arguments) => arguments.text(raw)));

/// The broker of `QUEUE_URL`: Valkey, Pub/Sub or SQS.
sealed class QueueAddress {
  /// What every queue name starts with, at most 16 lowercase letters,
  /// digits or dashes, empty when the address has none.
  final String prefix;

  /// The settings of a broker whose queue names start with [prefix].
  const QueueAddress(this.prefix);
}

/// Valkey, read as `VALKEY_URL` is, under the variable `QUEUE_URL`.
final class ValkeyQueueAddress extends QueueAddress {
  /// The address of the Valkey that holds the queues.
  final ValkeyUrl valkey;

  /// The queues on the Valkey of [valkey], their names starting with
  /// [prefix].
  const ValkeyQueueAddress({required this.valkey, String prefix = ''}) : super(prefix);
}

/// Google Cloud Pub/Sub.
final class PubSubAddress extends QueueAddress {
  /// Whether a missing topic is created.
  final bool isCreating;

  /// The Google Cloud project that holds the topics.
  final String project;

  /// The `host:port` of an emulator, or null for Pub/Sub itself.
  final String? emulator;

  /// The settings of Pub/Sub.
  const PubSubAddress._({
    required this.project,
    required this.emulator,
    required this.isCreating,
    required String prefix,
  }) : super(prefix);
}

/// Amazon SQS.
final class SqsAddress extends QueueAddress {
  /// Whether a missing queue is created.
  final bool isCreating;

  /// The region of the queues, such as `eu-west-3`.
  final String region;

  /// Where the calls are sent: SQS in [region], or a local stand-in.
  final Uri endpoint;

  /// The settings of SQS.
  const SqsAddress._({
    required this.region,
    required this.endpoint,
    required this.isCreating,
    required String prefix,
  }) : super(prefix);
}

/// The settings of the broker address [raw], an address of Valkey,
/// `pubsub://<project>` or `sqs://<region>`.
///
/// Throws an [AddressRefusal] naming `QUEUE_URL`.
///
/// ```dart
/// final address = readQueueAddress('sqs://eu-west-3') as SqsAddress;
/// address.endpoint; // https://sqs.eu-west-3.amazonaws.com/
/// ```
QueueAddress readQueueAddress(String raw) {
  final separator = raw.indexOf('://');
  if (separator > 0 && ValkeyUrl.speaks(raw.substring(0, separator))) {
    final valkey = ValkeyUrl.parse(raw: raw, variable: 'QUEUE_URL');
    return ValkeyQueueAddress(valkey: valkey, prefix: valkey.prefix);
  }
  final json = _read(op: _Op.queue, write: (arguments) => arguments.text(raw));
  final isCreating = json['create']! as bool;
  final prefix = json['prefix']! as String;
  return switch (json['kind']) {
    'pubsub' => PubSubAddress._(
      project: json['project']! as String,
      emulator: json['emulator'] as String?,
      isCreating: isCreating,
      prefix: prefix,
    ),
    _ => SqsAddress._(
      region: json['region']! as String,
      endpoint: Uri.parse(json['endpoint']! as String),
      isCreating: isCreating,
      prefix: prefix,
    ),
  };
}

/// A store of `BUCKET_URL`, whose two buckets are `<name>-public` and
/// `<name>-private`.
sealed class BucketAddress {
  /// The name both buckets start with, 3 to 55 lowercase letters, digits
  /// or dashes.
  final String name;

  /// The bucket of the public files, `<name>-public`.
  final String publicBucket;

  /// The bucket of the private files, `<name>-private`.
  final String privateBucket;

  /// The settings of the buckets named [name].
  const BucketAddress({
    required this.name,
    required this.publicBucket,
    required this.privateBucket,
  });
}

/// Buckets that speak the S3 API.
final class S3Address extends BucketAddress {
  /// The region the requests are signed for, `us-east-1` unless given.
  final String region;

  /// The server, or null for S3 itself.
  final Uri? endpoint;

  /// The access key, or null to use the role of the container.
  final String? accessKey;

  /// The secret of [accessKey], null exactly when it is.
  final String? secretKey;

  /// The settings of S3.
  const S3Address._({
    required super.name,
    required super.publicBucket,
    required super.privateBucket,
    required this.region,
    required this.endpoint,
    required this.accessKey,
    required this.secretKey,
  });
}

/// Buckets on Google Cloud Storage.
final class GcsAddress extends BucketAddress {
  /// The `host:port` of an emulator, or null for Cloud Storage itself.
  final String? emulator;

  /// The settings of Cloud Storage.
  const GcsAddress._({
    required super.name,
    required super.publicBucket,
    required super.privateBucket,
    required this.emulator,
  });
}

/// The settings of the bucket address [raw], `s3://<name>` or
/// `gs://<name>`.
///
/// Throws an [AddressRefusal] naming `BUCKET_URL`.
///
/// ```dart
/// readBucketAddress('gs://files').name; // files
/// ```
BucketAddress readBucketAddress(String raw) {
  final json = _read(op: _Op.bucket, write: (arguments) => arguments.text(raw));
  final name = json['name']! as String;
  final publicBucket = json['public_bucket']! as String;
  final privateBucket = json['private_bucket']! as String;
  return switch (json['kind']) {
    's3' => S3Address._(
      name: name,
      publicBucket: publicBucket,
      privateBucket: privateBucket,
      region: json['region']! as String,
      endpoint: switch (json['endpoint']) {
        final String text => Uri.parse(text),
        _ => null,
      },
      accessKey: json['access_key'] as String?,
      secretKey: json['secret_key'] as String?,
    ),
    _ => GcsAddress._(
      name: name,
      publicBucket: publicBucket,
      privateBucket: privateBucket,
      emulator: json['emulator'] as String?,
    ),
  };
}
