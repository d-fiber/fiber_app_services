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
import 'package:test/test.dart';

const notes = TableSchema(
  name: 'notes',
  columns: [
    ColumnSchema(
      name: 'id',
      sqlType: 'uuid',
      catalogType: 'uuid',
      isRequired: true,
      isPrimary: true,
    ),
    ColumnSchema(
      name: 'title',
      sqlType: 'text',
      catalogType: 'text',
      isRequired: true,
      isEncrypted: true,
    ),
  ],
);

List<VerificationGroup> groupsOf(VerificationStep step) => (step as VerificationRun).groups;

void main() {
  test('names a missing table with its create and a key it lacks', () {
    final verification = SchemaVerification(
      tables: [notes],
      isColumnKeys: false,
      isSearchKey: false,
    );
    final [presence] = groupsOf(verification.next(const []));
    expect(presence.isTransaction, isFalse);
    expect(presence.statements.single.parameters, ['notes']);
    final done = verification.next([
      [<List<String?>>[]],
    ]) as VerificationDone;
    expect(done.differences.map((difference) => difference.what), [
      'notes.title is encrypted, and DATABASE_ENCRYPTION_KEYS is not set.',
      'the table notes does not exist',
    ]);
    expect(done.differences.first.sql, isNull);
    expect(done.differences.last.sql, notes.createSql);
    expect(done.warnings, isEmpty);
  });

  test(
    'asks for every check of a present table, the catalog in a transaction',
    () {
      final verification = SchemaVerification(
        tables: [notes],
        isColumnKeys: true,
        isSearchKey: true,
      );
      final groups = groupsOf(
        (verification..next(const [])).next([
          [
            [
              ['true'],
            ],
          ],
        ]),
      );
      expect(groups, hasLength(8));
      expect(
        groups.map((group) => group.isTransaction).toList(),
        [
          false, false, false, false, false, false, true, false, //
        ],
      );
      final answers = groups.map((group) => group.statements.map((_) => <List<String?>>[]).toList()).toList();
      answers[0] = [
        [
          ['id', 'uuid', 'true', 'false'],
          ['title', 'text', 'false', 'false'],
        ],
      ];
      answers[4] = [
        [
          ['id'],
        ],
      ];
      final done = verification.next([
        for (var index = 0; index < answers.length; index++)
          if (index == 6) null else answers[index],
      ]) as VerificationDone;
      expect(
        done.differences.single.what,
        'notes.title accepts null, the model does not allow it',
      );
      expect(
        done.differences.single.sql,
        'ALTER TABLE "notes" ALTER COLUMN "title" SET NOT NULL;',
      );
    },
  );
}
