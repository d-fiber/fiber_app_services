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

import 'package:fiber_backend_services/fiber_backend_services.dart';
import 'package:fiber_backend_services/src/realtime/realtime_bus.dart';
import 'package:fiber_backend_services/testing.dart';

import '../models/gen/capabilities/database.dart';
import '../support/shop_database.dart';

void main() {
  useShopDatabase();

  late int reads;
  late LogRecorder log;

  setUp(() async {
    reads = 0;
    log = LogRecorder();
    Logger.configure(sink: log.call);
    await RealtimeCapability.useMemory();
  });

  Future<TableRealtime<Order, OrderWhere>> byOwner() async {
    final realtime = TableRealtime<Order, OrderWhere>(
      name: 'orders',
      table: 'orders',
      key: 'owner_id',
      primaryKey: const ['id'],
      read: (filter) {
        reads++;
        return orderTable.where(filter).one();
      },
      columns: OrderWhere.new,
      isPerCaller: true,
    );
    await TableRealtime.initialize([realtime]);
    addTearDown(TableRealtime.dispose);
    return realtime;
  }

  RealtimeEvent change({required int number, required String kind, required Order order}) => RealtimeEvent(
    topicId: 'orders:${order.ownerId}',
    data: jsonEncode({
      'change': number,
      'kind': kind,
      'primaryKey': {'id': order.id},
    }),
  );

  Map<String, Object?>? decoded(RealtimeEvent? event) =>
      event == null ? null : jsonDecode(event.data) as Map<String, Object?>;

  Future<Order> aliceOrder() async =>
      ok(await asCaller(caller: account(alice), body: () => orderTable.insert(orderDraft())));

  test(
    'shows the row to the caller who reads it, and left to one who does not',
    () async {
      final order = await aliceOrder();
      final realtime = await byOwner();
      final topic = realtime.topic(alice);
      final updated = change(number: 5, kind: 'updated', order: order);

      final seen = decoded(await realtime.view(updated, account(alice), topic));
      final hidden = decoded(await realtime.view(updated, account(bob), topic));

      expect(seen?['row'], containsPair('status', 'new'));
      expect(hidden, {
        'change': 5,
        'kind': 'left',
        'primaryKey': {'id': '${order.id}'},
      });
      expect(
        await realtime.view(
          change(number: 6, kind: 'created', order: order),
          account(bob),
          topic,
        ),
        isNull,
        reason: 'a creation nobody may read is not told',
      );
      expect(
        decoded(
          await realtime.view(change(number: 7, kind: 'deleted', order: order), account(bob), topic),
        ),
        {
          'change': 7,
          'kind': 'deleted',
          'primaryKey': {'id': '${order.id}'},
        },
        reason: 'a deletion carries the key alone',
      );
    },
  );

  test(
    'shows a row moved to another owner as left to the one before',
    () async {
      final order = await aliceOrder();
      await DatabaseCapability.unscopedSql(
        system: testSystem,
        sql: r'UPDATE orders SET owner_id = $1 WHERE id = $2',
        parameters: [bob, order.id],
      );
      final realtime = await byOwner();
      final updated = change(number: 8, kind: 'updated', order: order);

      final before = decoded(
        await realtime.view(updated, account(alice), realtime.topic(alice)),
      );
      final after = decoded(
        await realtime.view(updated, account(bob), realtime.topic(bob)),
      );

      expect(before?['kind'], 'left');
      expect(before, isNot(contains('row')));
      expect(after?['row'], containsPair('owner_id', '$bob'));
    },
  );

  test(
    'reads the row once per caller and event, whatever its sockets',
    () async {
      final order = await aliceOrder();
      final realtime = await byOwner();
      final topic = realtime.topic(alice);
      final updated = change(number: 5, kind: 'updated', order: order);

      final shown = await Future.wait([
        realtime.view(updated, account(alice), topic),
        realtime.view(updated, account(alice), topic),
        realtime.view(updated, account(bob), topic),
      ]);

      expect(reads, 2, reason: 'one read for alice, one for bob');
      expect(identical(shown[0], shown[1]), isTrue);
    },
  );

  test('drops and logs an event that is not a change of the table', () async {
    final realtime = await byOwner();
    final forged = RealtimeEvent(topicId: 'orders:$alice', data: '{"kind":"updated"}');

    expect(
      await realtime.view(forged, account(alice), realtime.topic(alice)),
      isNull,
    );
    expect(reads, 0);
    expect(
      log.entries.map((entry) => entry['message']),
      contains('event dropped, it is not a change of the table'),
    );
  });

  test('sends no row through the bus for a table read per caller', () async {
    final order = await aliceOrder();
    final realtime = await byOwner();
    final published = RealtimeBus.current.events([realtime.topic(alice)]).first;

    await realtime.announce(CreatedRow(id: 9, at: DateTime.now(), row: order));

    expect(jsonDecode((await published).data), {
      'change': 9,
      'kind': 'created',
      'primaryKey': {'id': '${order.id}'},
    });
  });
}
