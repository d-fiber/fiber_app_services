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

const id = ColumnSchema(
  name: 'id',
  sqlType: 'uuid',
  catalogType: 'uuid',
  isRequired: true,
  isPrimary: true,
);

const owner = ColumnSchema(
  name: 'owner_id',
  sqlType: 'uuid',
  catalogType: 'uuid',
  isRequired: true,
);

const secretNote = ColumnSchema(
  name: 'secret_note',
  sqlType: 'text',
  catalogType: 'text',
  isRequired: false,
  isSecret: true,
  readers: PolicySchema(
    isWriting: false,
    grantee: PolicyGrantee.role,
    role: 'auditor',
  ),
);

const notes = TableSchema(
  name: 'notes',
  columns: [
    id,
    owner,
    ColumnSchema(
      name: 'price',
      sqlType: 'numeric(10,2)',
      catalogType: 'numeric(10,2)',
      isRequired: false,
    ),
    secretNote,
  ],
  owner: 'owner_id',
  isAudited: true,
);

const members = MembershipSchema(
  column: 'team_id',
  table: 'team_members',
  group: 'team_id',
  member: 'account_id',
  memberType: 'uuid',
  role: 'role',
  writers: ['owner'],
);

const comments = TableSchema(
  name: 'comments',
  columns: [
    id,
    ColumnSchema(
      name: 'note_id',
      sqlType: 'uuid',
      catalogType: 'uuid',
      isRequired: true,
      references: ForeignKey(
        table: 'notes',
        column: 'id',
        onDelete: OnChange.cascade,
        parentDeletedAt: 'deleted_at',
      ),
    ),
    ColumnSchema(
      name: 'deleted_at',
      sqlType: 'timestamptz',
      catalogType: 'timestamp with time zone',
      isRequired: false,
    ),
  ],
  deletedAt: 'deleted_at',
  changedAt: 'changed_at',
);

void main() {
  test('reads the facts of a table from the kit', () {
    expect(notes.primaryKey, ['id']);
    expect(notes.textColumns, ['price']);
    expect(notes.isGuarded, isTrue);
    expect(notes.scopeColumn, 'owner_id');
    expect(notes.leadingColumns, ['owner_id']);
    expect(notes.auditTrigger, 'notes_audit');
    expect(notes.auditArguments, ['id', 'secret_note']);
    expect(notes.auditCall, "__audit_row__('id', 'secret_note')");
    expect(notes.exclusionSql, isEmpty);
    expect(comments.isGuarded, isFalse);
    expect(comments.scopeColumn, isNull);
  });

  test('writes the statements of a table, its index and its policy', () {
    final sql = notes.createSql;
    expect(sql, startsWith('CREATE TABLE "notes" (\n  "id" uuid PRIMARY KEY,'));
    expect(
      sql,
      contains('CREATE INDEX "notes_owner_id" ON "notes" ("owner_id");'),
    );
    expect(sql, contains(notes.auditSql));
    expect(sql, endsWith(notes.rowSecuritySql()));
    expect(
      notes.ownerIndexSql('owner_id'),
      'CREATE INDEX "notes_owner_id" ON "notes" ("owner_id");',
    );
  });

  test('puts the row-level security on another target, as text or typed', () {
    final copy = notes.rowSecuritySql('pg_temp."__expected_notes"');
    expect(copy, startsWith('ALTER TABLE pg_temp."__expected_notes" ENABLE'));
    expect(
      notes.textRowSecuritySql('"notes"'),
      contains("\"owner_id\"::text = current_setting('fiber.owner', true)"),
    );
    expect(comments.rowSecuritySql(), isEmpty);
  });

  test(
    'writes the condition of a column with limited readers',
    () => expect(
      notes.readableSql(secretNote),
      "current_setting('fiber.scope', true) = 'system' OR \"owner_id\" = "
      "nullif(current_setting('fiber.owner', true), '')::uuid OR "
      "current_setting('fiber.role', true) = 'auditor'",
    ),
  );

  test(
    'derives the soft cascade of a reference to a table that deletes softly',
    () {
      final [cascade] = comments.softCascades;
      expect(cascade.child, 'comments');
      expect(cascade.parent, 'notes');
      expect(cascade.childChangedAt, 'changed_at');
      expect(cascade.name, 'comments_note_id_soft_delete');
      expect(cascade.body, startsWith('DECLARE\n'));
      expect(cascade.statements, hasLength(3));
      expect(cascade.createSql, endsWith('"comments_note_id_soft_delete"();'));
    },
  );

  test('writes the SQL of each part of a declaration', () {
    expect(
      comments.columns[1].definition,
      '"note_id" uuid NOT NULL REFERENCES "notes" ("id") ON DELETE CASCADE',
    );
    expect(comments.columns[1].localDefinition, '"note_id" uuid NOT NULL');
    const index = IndexSchema(
      columns: [
        IndexColumn(name: 'owner_id'),
        IndexColumn(name: 'id', isDescending: true),
      ],
      isUnique: true,
    );
    expect(index.nameOn('notes'), 'notes_owner_id_id');
    expect(
      index.createSql('notes', name: 'x'),
      'CREATE UNIQUE INDEX "x" ON "notes" ("owner_id", "id" DESC);',
    );
    const grant = PolicySchema(
      isWriting: true,
      grantee: PolicyGrantee.signedIn,
      column: 'published',
      test: PolicyTest.isTrue,
    );
    expect(
      grant.conditionSql,
      "coalesce(current_setting('fiber.owner', true), '') <> '' AND "
      '"published" IS TRUE',
    );
    expect(
      grant.createSql('"notes"', 'grant_1'),
      startsWith('CREATE POLICY grant_1 ON "notes" USING ('),
    );
    expect(members.writersSql, "\"role\"::text IN ('owner')");
    expect(
      members.reachSql(isWriting: true),
      endsWith(" AND \"role\"::text IN ('owner'))"),
    );
    expect(
      members.reachSql(isWriting: false, isText: true),
      contains('"account_id"::text ='),
    );
    expect(
      const EnumSchema(name: 'mood', values: ["it's"]).createSql,
      "CREATE TYPE \"mood\" AS ENUM ('it''s');",
    );
    expect(
      const CompositeSchema(
        name: 'pair',
        fields: [CompositeField(name: 'x', type: 'int')],
      ).createSql,
      'CREATE TYPE "pair" AS ("x" int);',
    );
    const key = CompositeForeignKey(
      columns: ['a', 'b'],
      table: 'others',
      targets: ['x', 'y'],
      onUpdate: OnChange.setNull,
    );
    expect(key.shape, 'a,b>others.x,y');
    expect(
      key.sql,
      'FOREIGN KEY ("a", "b") REFERENCES "others" ("x", "y") ON UPDATE SET NULL',
    );
  });

  test('cuts a long name with the hash every language computes', () {
    expect(boundedName('short'), 'short');
    expect(boundedName('x' * 64), '${'x' * 54}_36fde000');
  });

  test('throws an ArgumentError that names a name the kit refuses', () {
    const bad = TableSchema(name: 'Bad', columns: [id]);
    expect(
      () => bad.createSql,
      throwsA(
        isA<ArgumentError>().having(
          (error) => error.message,
          'message',
          '"Bad" is not a lower-case identifier',
        ),
      ),
    );
  });
}
