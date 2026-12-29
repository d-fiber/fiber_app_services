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
import 'package:fiber_backend_services/src/smtp/suppression/postgres_suppression_list.dart';
import 'package:fiber_backend_services/testing.dart';

import '../../support/clients.dart';

void main() {
  const list = PostgresSuppressionList();
  final ada = MailAddress(email: 'ada@example.com');
  final bob = MailAddress(email: 'bob@example.com');

  setUp(() async {
    await TestDatabase.initialize();
    Migrations.registerOwn('mail');
    await Postgres.migrate();
  });
  tearDown(() async {
    await TestDatabase.dispose();
    Migrations.reset();
  });

  test('holds back an address once refused, whatever its case', () async {
    expect(await list.suppressedAmong([ada, bob]), isEmpty);
    await list.suppress(address: ada, reason: '550 [redacted] unknown');
    await list.suppress(address: ada, reason: 'a second refusal changes nothing');
    expect(await list.suppressedAmong([ada, bob]), {ada});
    expect(
      await list.suppressedAmong([MailAddress(email: 'ADA@example.com')]),
      hasLength(1),
    );
  });

  test('lets an address through again once lifted', () async {
    await list.suppress(address: ada, reason: '550 [redacted] unknown');
    await list.lift(ada);
    expect(await list.suppressedAmong([ada]), isEmpty);
  });

  test('keeps a fingerprint and the reason, never the address', () async {
    await list.suppress(address: ada, reason: '550 [redacted] unknown');
    final rows = await Postgres.unscopedSql(
      const System.trusted('test'),
      'SELECT address_hash, reason FROM __mail_suppressions__',
    );
    expect(rows, hasLength(1));
    final row = rows.single;
    expect(row.get(const Column<String>('address_hash')), hasLength(64));
    expect(row.get(const Column<String>('reason')), '550 [redacted] unknown');
    expect(
      row.get(const Column<String>('address_hash')),
      isNot(contains('ada')),
    );
  });
}
