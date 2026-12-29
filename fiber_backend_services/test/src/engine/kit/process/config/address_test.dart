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

import 'package:fiber_backend_services/src/engine/kit.dart';
import 'package:fiber_backend_services/src/engine/services.dart' show PostgresEncryption;
import 'package:test/test.dart';

Matcher _refusal({required String variable, required String expected, bool isForeignScheme = false}) =>
    isA<AddressRefusal>()
        .having((r) => r.variable, 'variable', variable)
        .having((r) => r.expected, 'expected', expected)
        .having((r) => r.isForeignScheme, 'unsupportedScheme', isForeignScheme);

void main() {
  test('reads a database address as scribe read it in Dart', () {
    final address = readDatabaseAddress(
      'postgres://app:p%40ss@db1:5433,10.0.0.2,[2001:db8::1]:6432/main'
      '?sslmode=disable&target_session_attrs=read-write&pool=20'
      '&pooler=transaction&schema=a.b',
      sharedBy: 3,
    );
    expect(
      address.hosts.map((host) => '${host.name} ${host.port} ${host.isSocket}').toList(),
      [
        'db1 5433 false',
        '10.0.0.2 5432 false',
        '2001:db8::1 6432 false',
      ],
    );
    expect(address.database, 'main');
    expect(address.user, 'app');
    expect(address.password, 'p@ss');
    expect(address.sslMode, 'disable');
    expect(address.encryption, PostgresEncryption.disable);
    expect(address.targetSession, 'read-write');
    expect(address.pool, 7);
    expect(address.schema, 'a.b');
    expect(address.isTransactionPooler, true);
    expect(address.queryTimeout, const Duration(seconds: 30));
    expect(address.lockTimeout, const Duration(seconds: 10));
    expect(address.idleTransactionTimeout, const Duration(minutes: 1));
    expect(address.connectTimeout, const Duration(seconds: 10));
    expect(address.slowQuery, const Duration(milliseconds: 500));
    final socket = readDatabaseAddress(
      'postgres://app:pw@%2Fvar%2Frun%2Fpostgresql%2F/main?port=6432',
    );
    expect(socket.hosts.single.name, '/var/run/postgresql/.s.PGSQL.6432');
    expect(socket.sslMode, 'disable');
    expect(socket.encryption, PostgresEncryption.disable);
  });

  test('refuses a database address against its variable', () {
    expect(
      () => readDatabaseAddress(
        'postgres://u:p@db/app?pool=1',
        variable: 'DATABASE_READ_URL',
      ),
      throwsA(_refusal(variable: 'DATABASE_READ_URL', expected: 'a pool from 2 to 100')),
    );
    expect(
      () => readDatabaseAddress(
        'postgres://u:p@db/app?sslmode=require',
        isCertificateAuthority: true,
      ),
      throwsA(
        _refusal(
          variable: 'DATABASE_CA_CERT',
          expected: 'a certificate used with sslmode=verify-full',
        ),
      ),
    );
    expect(
      () => readDatabaseAddress('mysql://app:pw@db/main'),
      throwsA(
        _refusal(
          variable: 'DATABASE_URL',
          expected: 'postgres:// or postgresql://',
          isForeignScheme: true,
        ),
      ),
    );
  });

  test('reads a mail address and refuses a plain one to another machine', () {
    final address = readMailAddress('SMTP://U:P@H.EXAMPLE.com:2525');
    expect(address.host, 'h.example.com');
    expect(address.port, 2525);
    expect(address.security, SmtpSecurity.startTls);
    expect(address.user, 'U');
    expect(address.password, 'P');
    expect(readMailAddress('smtp://:secret@h').user, isNull);
    expect(
      readMailAddress('smtp://mailpit:1025?tls=none').security,
      SmtpSecurity.none,
    );
    expect(
      () => readMailAddress('smtp://u:p@134744072:25?tls=none'),
      throwsA(
        _refusal(
          variable: 'MAIL_URL',
          expected:
              'tls=none only for a server on this machine, so that no password '
              'crosses a network in the clear',
        ),
      ),
    );
  });

  test('reads the provider an SMS address names', () {
    final twilio = readSmsAddress(
      'twilio://SK1:s@?account=AC1&from=+33 6 12 34 56 78',
    ) as TwilioAddress;
    expect(twilio.account, 'AC1');
    expect(twilio.user, 'SK1');
    expect(twilio.secret, 's');
    expect(twilio.from, '+33612345678');
    expect(twilio.endpoint, null);
    final ovh = readSmsAddress(
      'ovh://ak:as@?consumer=c&service=s&sender=x',
    ) as OvhAddress;
    expect(ovh.endpoint, Uri.https('eu.api.ovh.com'));
    final sns = readSmsAddress(
      'sns://KEY:SECRET@eu-west-3?sender_id=Scribe',
    ) as SnsAddress;
    expect(sns.region, 'eu-west-3');
    expect(sns.accessKey, 'KEY');
    expect(sns.secretKey, 'SECRET');
    expect(sns.senderId, 'Scribe');
    expect(
      () => readSmsAddress('brevo://k@?sender=S&endpoint=http://example.com'),
      throwsA(
        _refusal(variable: 'SMS_URL', expected: 'an https endpoint, or http on this machine'),
      ),
    );
  });

  test('reads a queue address of Pub/Sub or SQS', () {
    final sqs = readQueueAddress('sqs://eu-west-3?prefix=dev-') as SqsAddress;
    expect(sqs.endpoint, Uri.https('sqs.eu-west-3.amazonaws.com', '/'));
    expect(sqs.region, 'eu-west-3');
    expect(sqs.isCreating, false);
    expect(sqs.prefix, 'dev-');
    final pubsub = readQueueAddress(
      'pubsub://my-project-1?emulator=127.0.0.1:8085',
    ) as PubSubAddress;
    expect(pubsub.project, 'my-project-1');
    expect(pubsub.emulator, '127.0.0.1:8085');
    expect(
      () => readQueueAddress('sqs://eu-west-3?create=yes'),
      throwsA(_refusal(variable: 'QUEUE_URL', expected: 'create=true or create=false')),
    );
  });

  test('reads a bucket address of S3 or Cloud Storage', () {
    final s3 = readBucketAddress(
      's3://key:se%2Fcret@files?endpoint=http://seaweedfs:8333',
    ) as S3Address;
    expect(s3.name, 'files');
    expect(s3.region, 'us-east-1');
    expect(s3.endpoint?.host, 'seaweedfs');
    expect(s3.accessKey, 'key');
    expect(s3.secretKey, 'se/cret');
    expect(readBucketAddress('gs://files'), isA<GcsAddress>());
    expect(
      () => readBucketAddress('s3://key@files?region=x'),
      throwsA(_refusal(variable: 'BUCKET_URL', expected: 'key:secret@ before the name')),
    );
  });

  test('names the two buckets of an address', () {
    final address = readBucketAddress('gs://files');
    expect(address.publicBucket, 'files-public');
    expect(address.privateBucket, 'files-private');
  });

  test('says how a session of the database is set up', () {
    final direct = readDatabaseAddress('postgres://a:b@db/m?schema=app');
    expect(direct.onOpen, endsWith('SET search_path TO "app"'));
    expect(direct.localSettings, isEmpty);
    expect(direct.hostsLabel, 'db:5432');
    final pooled = readDatabaseAddress(
      'postgres://a:b@db/m?pooler=transaction',
    );
    expect(pooled.onOpen, isNull);
    expect(
      pooled.localSettings.map((setting) => setting.name).toList(),
      [
        'statement_timeout',
        'lock_timeout',
        'idle_in_transaction_session_timeout',
        'TimeZone',
      ],
    );
  });

  test('reads a queue on Valkey, refused as every other address', () {
    final queue = readQueueAddress('valkey://valkey:6379?prefix=jobs');
    expect(queue, isA<ValkeyQueueAddress>());
    expect(queue.prefix, 'jobs');
    expect(
      () => readQueueAddress('valkey://valkey?pool=0'),
      throwsA(isA<AddressRefusal>()),
    );
  });
}
