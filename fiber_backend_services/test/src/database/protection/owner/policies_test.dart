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

import 'dart:async';

import 'package:fiber_backend_services/fiber_backend_services.dart';
import 'package:fiber_backend_services/src/database/protection/owner/row_scope.dart';
import 'package:fiber_backend_services/testing.dart';

import '../../../support/clients.dart';
import '../../models/gen/capabilities/database.dart';
import '../../support/shop_database.dart';

void main() {
  useShopDatabase();

  group('policies', () {
    AuthenticatedCaller role({required String id, required String role}) => AuthenticatedCaller(id: id, role: role);

    Future<_Written> write() => asCaller(
      caller: account(alice),
      body: () async {
        final draft = ok(
          await articleTable.insert(
            ArticleDraft(id: ArticleId(Identifier.next()), title: 'draft'),
          ),
        );
        final public = ok(
          await articleTable.insert(
            ArticleDraft(
              id: ArticleId(Identifier.next()),
              title: 'public',
              published: true,
            ),
          ),
        );
        return _Written(draft: draft, public: public);
      },
    );

    test(
      'lets anyone read the rows a read policy grants, and no more',
      () async {
        final made = await write();
        final draft = made.draft;
        final public = made.public;
        Future<List<String>> titles(Caller caller) => asCaller(
          caller: caller,
          body: () async =>
              (await articleTable.all.order((o) => o.title).get()).map((article) => article.title).toList(),
        );
        expect(await titles(account(alice)), ['draft', 'public']);
        expect(await titles(account(bob)), ['public']);
        expect(await titles(Caller.anonymous), ['public']);
        expect(
          await asCaller(
            caller: account(bob),
            body: () => articleTable.where((o) => o.id.eq(draft.id)).count(),
          ),
          0,
        );
        final edit = await asCaller(
          caller: account(bob),
          body: () => articleTable.where((o) => o.id.eq(public.id)).update((o) => o.title('taken')),
        );
        expect(
          edit,
          isA<Written<int>>().having((ok) => ok.value, 'rows', 0),
          reason: 'a read policy grants no write',
        );
        expect(
          await asCaller(
            caller: account(bob),
            body: () => articleTable.insert(
              ArticleDraft(
                id: ArticleId(Identifier.next()),
                ownerId: alice,
                title: 'forged',
              ),
            ),
          ),
          isA<Rejected<Article>>(),
          reason: 'a row named for someone else stays refused without a grant',
        );
      },
    );

    test('hides a column from the callers who may not read it', () async {
      final made = await write();
      final public = made.public;
      ok(
        await articleTable.unscoped(testSystem).where((o) => o.id.eq(public.id)).update((o) => o.note('internal')),
      );
      Future<String?> noteAs(Caller caller) => asCaller(
        caller: caller,
        body: () async => (await articleTable.where((o) => o.id.eq(public.id)).one())!.note,
      );
      expect(await noteAs(account(alice)), 'internal', reason: 'the owner');
      expect(await noteAs(role(id: bob, role: 'editor')), 'internal');
      expect(await noteAs(account(bob)), isNull);
      expect(await noteAs(Caller.anonymous), isNull);
      expect(
        (await articleTable.unscoped(testSystem).where((o) => o.id.eq(public.id)).one())!.note,
        'internal',
      );
      final returned = await asCaller(
        caller: account(bob),
        body: () => articleTable.insert(
          ArticleDraft(
            id: ArticleId(Identifier.next()),
            title: 'mine',
            note: 'my own',
          ),
        ),
      );
      expect(ok(returned).note, 'my own', reason: 'bob owns what he writes');
    });

    test(
      'finds an encrypted column by its blind index, and keeps it unique',
      () async {
        await asCaller(
          caller: account(alice),
          body: () async {
            ArticleDraft draft(String code) => ArticleDraft(
              id: ArticleId(Identifier.next()),
              title: code,
              code: code,
            );
            final first = ok(await articleTable.insert(draft('A-1')));
            expect(first.code, 'A-1');
            final found = await articleTable.where((o) => o.code.eq('A-1')).one();
            expect(found?.id, first.id);
            expect(await articleTable.where((o) => o.code.eq('a-1')).count(), 0);
            expect(
              refusalKind(await articleTable.insert(draft('A-1'))),
              RefusalKind.conflict,
              reason: 'the index keeps the encrypted column unique',
            );
            ok(
              await articleTable.where((o) => o.id.eq(first.id)).update((o) => o.code('B-2')),
            );
            expect(await articleTable.where((o) => o.code.eq('A-1')).count(), 0);
            expect(
              await articleTable.where((o) => o.code.isIn(['B-2', 'C-3'])).count(),
              1,
            );
          },
        );
        final stored = await Postgres.unscopedSql(
          testSystem,
          'SELECT code, code_hash FROM articles WHERE code IS NOT NULL',
        );
        final row = stored.single;
        expect(row.get(const Column<String>('code')), startsWith('fiber1.'));
        expect(
          row.get(const Column<String>('code_hash')),
          pgBlindIndex('B-2', 'articles.code'),
        );
      },
    );

    test('lets a role write every row a write policy grants', () async {
      final made = await write();
      final draft = made.draft;
      final editor = role(id: bob, role: 'editor');
      expect(
        ok(
          await asCaller(
            caller: editor,
            body: () => articleTable.where((o) => o.id.eq(draft.id)).update((o) => o.title('edited')),
          ),
        ),
        1,
      );
      final forAlice = ok(
        await asCaller(
          caller: editor,
          body: () => articleTable.insert(
            ArticleDraft(
              id: ArticleId(Identifier.next()),
              ownerId: alice,
              title: 'for alice',
            ),
          ),
        ),
      );
      expect(forAlice.ownerId, alice);
      expect(
        await asCaller(caller: editor, body: () => articleTable.all.count()),
        3,
        reason: 'a write grant reads the rows it writes',
      );
    });

    test(
      'keeps a table with no owner to the callers its policies grant',
      () async {
        final notice = AnnouncementDraft(
          id: AnnouncementId(Identifier.next()),
          body: 'maintenance',
        );
        expect(
          await asCaller(
            caller: account(alice),
            body: () => announcementTable.insert(notice),
          ),
          isA<Rejected<Announcement>>(),
          reason: 'a signed-in caller only reads',
        );
        ok(
          await asCaller(
            caller: role(id: bob, role: 'admin'),
            body: () => announcementTable.insert(notice),
          ),
        );
        expect(
          await asCaller(caller: account(alice), body: () => announcementTable.all.count()),
          1,
        );
        expect(
          await asCaller(caller: Caller.anonymous, body: () => announcementTable.all.count()),
          0,
        );
        expect(
          () => announcementTable.all.count(),
          throwsA(isA<UnscopedAccessError>()),
        );
        expect(await announcementTable.unscoped(testSystem).all.count(), 1);
      },
    );

    test(
      'holds the same grants in the row-level security of Postgres',
      () async {
        await write();
        Future<int> countAs(RowScope scope) async {
          final rows = await Postgres.execute(
            sql: 'SELECT count(*)::int FROM articles',
            parameters: const [],
            scope: scope,
          );
          return rows.single[0]! as int;
        }

        expect(await countAs(RowScope.owner(owner: alice)), 2);
        expect(await countAs(RowScope.owner(owner: bob)), 1);
        expect(await countAs(RowScope.nobody()), 1);
        expect(await countAs(RowScope.owner(owner: bob, role: 'editor')), 2);
      },
    );

    test(
      'reads the memberships of a shared table through their index',
      () async {
        final plan = await Postgres.transaction(() async {
          await Postgres.execute(
            sql: 'SET LOCAL enable_seqscan = off',
            parameters: const [],
            scope: RowScope.owner(owner: alice),
          );
          final rows = await Postgres.execute(
            sql: 'EXPLAIN SELECT * FROM documents',
            parameters: const [],
            scope: RowScope.owner(owner: alice),
          );
          return rows.map((row) => row[0]! as String).toList().join('\n');
        });
        expect(plan, contains('team_members'), reason: plan);
        expect(plan, isNot(contains('Seq Scan on team_members')), reason: plan);
      },
    );

    test('verify accepts policies that compare the owner as text, with a '
        'warning that gives the policies of the model', () async {
      final recorder = LogRecorder();
      Logger.configure(sink: recorder.call);
      const textCondition =
          "current_setting('fiber.scope', true) = 'system' OR "
          "\"owner_id\"::text = current_setting('fiber.owner', true)";
      Future<void> replacePolicy(String create) async {
        await Postgres.unscopedSql(
          testSystem,
          'DROP POLICY owner_scope ON orders',
        );
        await Postgres.unscopedSql(testSystem, create);
      }

      await replacePolicy(
        'CREATE POLICY owner_scope ON orders USING ($textCondition) '
        'WITH CHECK ($textCondition)',
      );
      addTearDown(
        () => replacePolicy(
          orderTable.schema.rowSecuritySql().split('\n').last,
        ),
      );

      await Postgres.verify([orderTable.schema]);

      final model =
          'DROP POLICY "owner_scope" ON "orders";\n'
          '${orderTable.schema.rowSecuritySql()}';
      expect(
        [
          for (final entry in recorder.entries)
            if (entry['scope'] == 'database:verify') entry['sql'],
        ],
        [model],
        reason: 'the warning gives the policies of the model',
      );
    });

    test('verify names a policy the database lacks', () async {
      await Postgres.unscopedSql(
        testSystem,
        'DROP POLICY grant_2 ON articles',
      );
      await expectLater(
        Postgres.verify([articleTable.schema]),
        throwsA(
          isA<SchemaMismatchError>().having(
            (error) => error.message,
            'message',
            allOf(
              contains(
                'articles keeps its rows from some callers, and its row-level '
                'security is not the policies of the model',
              ),
              contains(
                'CREATE POLICY grant_2 ON "articles" USING '
                "(current_setting('fiber.role', true) = 'editor')",
              ),
            ),
          ),
        ),
      );
      await Postgres.unscopedSql(
        testSystem,
        articleTable.schema.policies[1].createSql('articles', 'grant_2'),
      );
      await Postgres.verify([articleTable.schema]);
    });
  });
}

/// The draft and the published article alice wrote.
final class _Written {
  final Article draft;
  final Article public;

  const _Written({required this.draft, required this.public});
}
