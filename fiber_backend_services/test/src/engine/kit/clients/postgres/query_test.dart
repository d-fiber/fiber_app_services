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

ColumnSchema _column({required String name, required String type, bool isPrimary = false, bool isRequired = false}) =>
    ColumnSchema(
      name: name,
      sqlType: type,
      catalogType: type,
      isRequired: isPrimary || isRequired,
      isPrimary: isPrimary,
    );

TableAccess _notes({String? deletedAt}) => TableAccess(
  schema: TableSchema(
    name: 'notes',
    columns: [
      _column(name: 'id', type: 'uuid', isPrimary: true),
      _column(name: 'owner_id', type: 'uuid', isRequired: true),
      _column(name: 'rank', type: 'integer', isRequired: true),
      ?(deletedAt == null ? null : _column(name: deletedAt, type: 'timestamptz')),
    ],
    owner: 'owner_id',
    deletedAt: deletedAt,
  ),
  owner: 'owner_id',
  keys: const ['id'],
);

const AccessCaller _member = AccessCaller.account(id: 'a1', role: 'member');

void main() {
  group('QueryWriter', () {
    test('compiles a read with its condition, the owner filter and the deletion mark', () {
      // Arrange
      final writer = QueryWriter(
        access: _notes(deletedAt: 'deleted_at'),
        caller: _member,
        end: const QueryRows(limit: 21, offset: 40),
        isUnscoped: false,
        isTransaction: false,
        orderColumns: const ['rank'],
        orderDescending: const [true],
        nullsFirst: const {'rank': false},
      )..compare(column: 'rank', operator: 4, value: 3);

      // Act
      final answer = writer.compile() as QueryCompiled;

      // Assert
      expect(
        answer.sql,
        r'SELECT to_jsonb(t) AS row FROM "notes" AS t WHERE ("rank" > $1 AND t."owner_id" = $2 AND '
        r'"deleted_at" IS NULL) ORDER BY "rank" DESC NULLS LAST LIMIT $3 OFFSET $4',
      );
      expect(answer.parameters, [3, 'a1', 21, 40]);
      expect(answer.run.isRead, isTrue);
      expect(answer.run.settings!.map((setting) => setting.value).toList(), ['a1', '', 'member']);
      expect(answer.run.isBypass, isFalse);
    });

    test('reads the values of a cursor back as parameters', () {
      // Arrange
      final writer = QueryWriter(
        access: _notes(),
        caller: _member,
        end: QueryRows(limit: 3, isKeyset: true, after: keysetCursor([7, 'k1'])),
        isUnscoped: false,
        isTransaction: false,
        orderColumns: const ['rank'],
        orderDescending: const [false],
      );

      // Act
      final answer = writer.compile() as QueryCompiled;

      // Assert
      expect(
        answer.sql,
        r'SELECT to_jsonb(t) AS row FROM "notes" AS t WHERE ((("rank" > $1) OR ("rank" = $2 AND "id" > $3)) '
        r'AND t."owner_id" = $4) ORDER BY "rank" ASC, "id" ASC LIMIT $5',
      );
      expect(answer.parameters, [7, 7, 'k1', 'a1', 3]);
    });

    test('refuses a cursor it did not give, a lock outside a transaction and a bad name', () {
      // Arrange
      QueryAnswer compile({required QueryEnd end, String column = 'rank'}) => (QueryWriter(
        access: _notes(),
        caller: _member,
        end: end,
        isUnscoped: false,
        isTransaction: false,
      )..compare(column: column, operator: 0, value: 1)).compile();

      // Act
      final forged = compile(end: const QueryRows(limit: 2, isKeyset: true, after: 'nope'));
      final locked = compile(end: const QueryRows(limit: 2, lock: QueryLock.forUpdate));
      final named = compile(end: const QueryExists(), column: 'Rank');

      // Assert
      expect(forged, isA<QueryForgedCursor>());
      expect((locked as QueryStateError).message, startsWith('A query that locks its rows'));
      expect(named, isA<QueryValueError>().having((error) => error.value, 'value', 'Rank'));
    });

    test('names the values of a write before those of its condition', () {
      // Arrange
      final writer = QueryWriter(
        access: _notes(),
        caller: _member,
        end: const QueryWrites(write: AccessWrite.update, increments: ['rank'], isReturning: true),
        isUnscoped: false,
        isTransaction: false,
        values: const ['{}', 2],
      )..compare(column: 'id', operator: 0, value: 'k1');

      // Act
      final answer = writer.compile() as QueryCompiled;

      // Assert
      expect(answer.sql, startsWith(r'UPDATE "notes" AS t SET "rank" = t."rank" + $1 WHERE ("id" = $2 AND '));
      expect(answer.sql, endsWith(' RETURNING to_jsonb(t) AS row'));
      expect(answer.parameters, [2, 'k1', 'a1']);
      expect(answer.run.isRead, isFalse);
    });

    test('filters a related table under its own owner filter', () {
      // Arrange
      final writer =
          QueryWriter(
              access: null,
              caller: _member,
              end: const QueryConditionAlone(),
              isUnscoped: false,
              isTransaction: false,
            )
            ..all(2)
            ..text(column: 'title', match: 2, text: '50%')
            ..related(table: _notes(), column: 'id', target: 'owner_id', isExisting: true, count: 0);

      // Act
      final answer = writer.compile() as QueryCompiled;

      // Assert
      expect(
        answer.sql,
        '("title" ILIKE \$1 ESCAPE \'\\\' AND t."id" IN (SELECT "owner_id" FROM "notes" AS t WHERE '
        r'(t."owner_id" = $2)))',
      );
      expect(answer.parameters, [r'%50\%%', 'a1']);
    });

    test('refuses a table of owners outside a request, and a write the caller may not make', () {
      // Arrange
      final outside = QueryWriter(
        access: _notes(),
        caller: const AccessCaller.outside(),
        end: const QueryExists(),
        isUnscoped: false,
        isTransaction: false,
      );
      final anonymous = QueryWriter(
        access: _notes(),
        caller: const AccessCaller.anonymous(),
        end: const QueryWrites(write: AccessWrite.delete),
        isUnscoped: false,
        isTransaction: false,
      );

      // Act
      final unscoped = outside.compile();
      final denied = anonymous.compile();

      // Assert
      expect((unscoped as QueryUnscoped).table, 'notes');
      expect(denied, isA<QueryDenied>());
    });
  });
}
