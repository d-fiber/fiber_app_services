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
import 'dart:convert';
import 'dart:io';

import 'package:fiber_backend_services/fiber_backend_services.dart';
import 'package:fiber_backend_services/src/clients/valkey/connection/valkey_client.dart';
import 'package:fiber_backend_services/src/clients/valkey/connection/valkey_url.dart';
import 'package:fiber_backend_services/src/database/reaction/reactions.dart';
import 'package:fiber_backend_services/src/realtime/realtime_bus.dart';
import 'package:fiber_backend_services/src/realtime/transport/realtime_transport.dart';
import 'package:fiber_backend_services/src/service/startup/capabilities/capability.dart';
import 'package:fiber_backend_services/src/service/startup/capabilities/database_setup.dart';
import 'package:fiber_backend_services/testing.dart';

import '../models/gen/capabilities/database.dart';

const String _first = '01a0f000-0000-7000-8000-000000000001';

const String _second = '01a0f000-0000-7000-8000-000000000002';

const System _system = System.trusted('tests');

const Caller _anyone = AuthenticatedCaller(id: 'ana', role: 'user');

final DateTime _placedAt = DateTime.utc(2026, 10, 17, 9);

Parcel _parcel({String id = _first, String status = 'new', String? notes}) => Parcel(
  id: ParcelId(id),
  status: status,
  notes: notes,
  placedAt: _placedAt,
);

Future<TableRealtime<Parcel, ParcelWhere>> _byId() => _initialized(
  TableRealtime<Parcel, ParcelWhere>(
    name: 'parcels',
    table: 'parcels',
    key: 'id',
    primaryKey: const ['id'],
    read: (filter) => parcelTable.where(filter).one(),
    columns: ParcelWhere.new,
    isWholeTable: true,
  ),
);

Future<TableRealtime<Parcel, ParcelWhere>> _byStatus() => _initialized(
  TableRealtime<Parcel, ParcelWhere>(
    name: 'parcels',
    table: 'parcels',
    key: 'status',
    primaryKey: const ['id'],
    read: (filter) => parcelTable.where(filter).one(),
    columns: ParcelWhere.new,
  ),
);

/// [realtime], started in the engine until the test ends.
Future<TableRealtime<Parcel, ParcelWhere>> _initialized(TableRealtime<Parcel, ParcelWhere> realtime) async {
  await TableRealtime.initialize([realtime]);
  addTearDown(TableRealtime.dispose);
  return realtime;
}

Map<String, Object?> _decoded(RealtimeEvent event) => jsonDecode(event.data) as Map<String, Object?>;

final class _Refusing implements RealtimeTransport {
  final TransportListener _listener;
  int refusals;
  int tries = 0;

  _Refusing({required this._listener, required this.refusals});

  @override
  Future<void> get ready => Future.value();

  @override
  Future<void> publish({required String topicId, required String payload}) async {
    tries++;
    if (refusals-- > 0) throw const Refusal.unavailable(message: 'Valkey is down');
    scheduleMicrotask(() => _listener.onMessage(topicId, payload, null));
  }

  @override
  Future<String> publishKept({
    required String topicId,
    required String payload,
    required String family,
    required int keep,
  }) => throw UnimplementedError();

  @override
  Future<KeptEvents> keptAfter({required String family, required String after, required int limit}) =>
      throw UnimplementedError();

  @override
  Future<void> markGap(String family, {required int keep}) => throw UnimplementedError();

  @override
  Future<void> publishPresence({required String topicId, required String payload}) => throw UnimplementedError();

  @override
  Future<Map<String, String>> presenceOn(String topicId) => throw UnimplementedError();

  @override
  Future<void> holdPresence({required String topicId, required Map<String, String> entries, required Duration keep}) =>
      throw UnimplementedError();

  @override
  Future<bool> dropPresence({required String topicId, required String ref}) => throw UnimplementedError();

  @override
  Future<void> dispose() async {}
}

void main() {
  late LogRecorder log;

  setUp(() async {
    log = LogRecorder();
    Logger.configure(sink: log.call);
    await RealtimeCapability.useMemory();
  });

  tearDown(Logger.reset);

  group('topics', () {
    test('names the whole table and each value of its key', () async {
      final realtime = await _byId();
      expect(realtime.topic().id, 'parcels');
      expect(realtime.topic(const ParcelId(_first)).id, 'parcels:$_first');
    });

    test('refuses the whole topic of a table sent by key alone', () async {
      expect((await _byStatus()).topic, throwsArgumentError);
      expect((await _byStatus()).topic('paid').id, 'parcels:paid');
    });

    test(
      'refuses a name no topic can hold',
      () => expect(
        () => TableRealtime<Parcel, ParcelWhere>(
          name: 'Parcels',
          table: 'parcels',
          key: 'id',
          primaryKey: const ['id'],
          read: (filter) => parcelTable.where(filter).one(),
          columns: ParcelWhere.new,
        ),
        throwsArgumentError,
      ),
    );
  });

  group('lifecycle', () {
    TableRealtime<Parcel, ParcelWhere> declared() => TableRealtime<Parcel, ParcelWhere>(
      name: 'parcels',
      table: 'parcels',
      key: 'id',
      primaryKey: const ['id'],
      read: (filter) => parcelTable.where(filter).one(),
      columns: ParcelWhere.new,
      isWholeTable: true,
    );

    test('refuses a change announced before its realtime is initialized', () async {
      // Arrange
      TableRealtime.dispose();
      final realtime = declared();

      // Act
      final announced = realtime.announce(CreatedRow(id: 1, at: _placedAt, row: _parcel()));

      // Assert
      await expectLater(
        announced,
        throwsA(isA<NotInitializedError>().having((error) => error.name, 'name', 'TableRealtime')),
      );
      expect(TableRealtime.isInitialized.value, isFalse);
    });

    test('starts the realtimes with the database, and lets go of them at its teardown', () async {
      // Arrange
      final realtime = declared();
      final database = DatabaseSetup(realtimes: [realtime]);
      final setup = CapabilitySetup(
        environment: Environment({'DATABASE_URL': Platform.environment['DATABASE_TEST_URL'] ?? ''}),
        isolates: 1,
      );
      await database.initialize(setup);
      final initialized = TableRealtime.initializedCount;

      // Act
      await database.dispose();

      // Assert
      expect(initialized, 1);
      expect(TableRealtime.initializedCount, 0);
      expect(TableRealtime.isInitialized.value, isFalse);
      await expectLater(
        realtime.announce(CreatedRow(id: 2, at: _placedAt, row: _parcel())),
        throwsA(isA<NotInitializedError>()),
      );
    });

    test('refuses two realtimes of one name', () async {
      // Arrange
      final realtimes = [declared(), declared()];

      // Act
      final initialized = TableRealtime.initialize(realtimes);

      // Assert
      await expectLater(initialized, throwsA(isA<DuplicateDeclarationError>()));
      expect(TableRealtime.initializedCount, 0);
    });
  });

  group('announce', () {
    test(
      'sends a created row on the whole topic and on its key, encoded once',
      () async {
        final realtime = await _byId();
        final whole = (await realtime.events()).first;
        final keyed = (await realtime.events(const ParcelId(_first))).first;
        await realtime.announce(
          CreatedRow(id: 7, at: _placedAt, row: _parcel()),
        );
        final event = await whole;
        expect(event.topicId, 'parcels');
        expect(_decoded(event), {
          'change': 7,
          'kind': 'created',
          'primaryKey': {'id': _first},
          'row': _parcel().toJson(),
        });
        expect((await keyed).data, event.data);
      },
    );

    test(
      'sends an update on the topics of the value before and after',
      () async {
        final realtime = await _byStatus();
        final left = (await realtime.events('new')).first;
        final joined = (await realtime.events('paid')).first;
        await realtime.announce(
          UpdatedRow(
            id: 8,
            at: _placedAt,
            before: _parcel(),
            after: _parcel(status: 'paid'),
          ),
        );
        for (final event in [await left, await joined]) {
          expect(_decoded(event)['kind'], 'updated');
          expect(
            (_decoded(event)['row']! as Map<String, Object?>)['status'],
            'paid',
            reason: 'both topics receive the row as it is now',
          );
        }
      },
    );

    test('sends a deleted row as it was', () async {
      final realtime = await _byId();
      final keyed = (await realtime.events(const ParcelId(_first))).first;
      await realtime.announce(
        DeletedRow(
          id: 9,
          at: _placedAt,
          row: _parcel(status: 'gone'),
        ),
      );
      final event = _decoded(await keyed);
      expect(event['kind'], 'deleted');
      expect((event['row']! as Map<String, Object?>)['status'], 'gone');
    });

    test('sends a row too large for an event without it', () async {
      final realtime = await _byId();
      final whole = (await realtime.events()).first;
      final notes = 'x' * RealtimeCapability.maxEventBytes;
      await realtime.announce(
        CreatedRow(
          id: 7,
          at: _placedAt,
          row: _parcel(notes: notes),
        ),
      );
      expect(_decoded(await whole), {
        'change': 7,
        'kind': 'created',
        'primaryKey': {'id': _first},
      });
    });

    test('skips and logs a value no topic key can hold', () async {
      final realtime = await _byStatus();
      final sent = <RealtimeEvent>[];
      final subscription = RealtimeBus.current.events([Topic(name: 'parcels')]).listen(sent.add);
      addTearDown(subscription.cancel);
      await realtime.announce(
        CreatedRow(
          id: 7,
          at: _placedAt,
          row: _parcel(status: 'in transit'),
        ),
      );
      await pumpEventQueue();
      expect(sent, isEmpty);
      expect(log.entries.single['message'], 'change not announced on its key');
    });

    test('logs, counts and drops an event Valkey never takes', () async {
      Metrics.reset();
      final client = await ValkeyClient.initialize(ValkeyUrl.parse(raw: 'valkey://127.0.0.1:1'));
      addTearDown(client.dispose);
      final bus = await RealtimeBus.initializeOver(client);
      addTearDown(bus.dispose);
      RealtimeBus.current = bus;
      await (await _byId()).announce(
        CreatedRow(id: 7, at: _placedAt, row: _parcel()),
      );
      final lost = [
        for (final entry in log.entries)
          if (entry['message'] == 'change not announced') entry,
      ];
      expect(
        lost.map((entry) => entry['topic']).toList(),
        unorderedEquals(['parcels', 'parcels:$_first']),
        reason: 'one line per topic',
      );
      expect(
        lost.map((entry) => '${entry['severity']} ${entry['attempts']}').toSet(),
        {
          'ERROR ${TableRealtime.retryWaits.length + 1}',
        },
      );
      expect(
        Metrics.render(),
        contains('scribe_realtime_events_lost_total{family="parcels"} 2'),
      );
    });

    test('tries again an event Valkey refused, and sends it once', () async {
      Metrics.reset();
      late _Refusing transport;
      RealtimeBus.current = await RealtimeBus.initializeThrough(
        (listener) => transport = _Refusing(listener: listener, refusals: 2),
      );
      final realtime = await _byStatus();
      final sent = <RealtimeEvent>[];
      final subscription = (await realtime.events('new')).listen(sent.add);
      addTearDown(subscription.cancel);
      await realtime.announce(
        CreatedRow(id: 7, at: _placedAt, row: _parcel()),
      );
      await pumpEventQueue();
      expect(sent.map((event) => _decoded(event)['change']).toList(), [7]);
      expect(transport.tries, 3);
      expect(
        log.entries.where(
          (entry) => entry['message'] == 'change not announced',
        ),
        isEmpty,
      );
      expect(
        Metrics.render(),
        contains(
          'scribe_realtime_event_delay_seconds_count{family="parcels"} 1',
        ),
      );
    });
  });

  group('over Postgres', () {
    setUp(() async {
      await TestDatabase.initialize();
      Migrations.register('test', [
        Migration(name: 'create_parcels', sql: parcelTable.schema.createSql),
      ]);
    });

    tearDown(() async {
      await Reactions.reset();
      await TestDatabase.dispose();
      Migrations.reset();
    });

    Future<TableRealtime<Parcel, ParcelWhere>> followedRealtime() async {
      final realtime = await _byId();
      TableClient<Parcel, ParcelId, ParcelWhere, ParcelUpdate, ParcelDraft>(
        schema: parcelTable.schema,
        read: parcelTable.read,
        write: parcelTable.write,
        columns: parcelTable.columns,
        updates: parcelTable.updates,
        announcer: realtime.announce,
      );
      return realtime;
    }

    Future<List<Row>> sql(String text) => DatabaseCapability.unscopedSql(system: _system, sql: text);

    Future<int> outbox() async => (await sql(
      'SELECT count(*)::int AS n FROM __trigger_outbox__',
    )).single.get(const Column<int>('n'));

    test(
      'announces each committed write, and none that rolled back',
      () async {
        final realtime = await _byId();
        TableClient<Parcel, ParcelId, ParcelWhere, ParcelUpdate, ParcelDraft>(
          schema: parcelTable.schema,
          read: parcelTable.read,
          write: parcelTable.write,
          columns: parcelTable.columns,
          updates: parcelTable.updates,
          announcer: realtime.announce,
        );
        await DatabaseCapability.migrate();
        final sent = <Map<String, Object?>>[];
        final subscription = (await realtime.events()).listen(
          (event) => sent.add(_decoded(event)),
        );
        addTearDown(subscription.cancel);
        await DatabaseCapability.unscopedSql(
          system: _system,
          sql: "INSERT INTO parcels (id, status) VALUES ('$_first', 'new')",
        );
        await expectLater(
          DatabaseCapability.transaction(() async {
            await DatabaseCapability.unscopedSql(
              system: _system,
              sql: "INSERT INTO parcels (id, status) VALUES ('$_second', 'new')",
            );
            throw StateError('rolled back');
          }),
          throwsStateError,
        );
        await DatabaseCapability.unscopedSql(system: _system, sql: 'DELETE FROM parcels');
        while (await Reactions.deliver() > 0) {}
        await pumpEventQueue();
        expect(
          sent.map((event) => event['kind']).toList(),
          [
            'created',
            'deleted',
          ],
        );
        expect(sent.map((event) => event['primaryKey']).toList(), everyElement({'id': _first}));
        expect(
          sent.first['change']! as int,
          lessThan(sent.last['change']! as int),
        );
      },
    );

    test(
      'captures no change only it follows while nobody follows the table',
      () async {
        final realtime = await followedRealtime();
        await DatabaseCapability.migrate();
        await sql("INSERT INTO parcels (id, status) VALUES ('$_first', 'new')");
        await sql("UPDATE parcels SET status = 'paid'");
        expect(await outbox(), 0, reason: 'no client follows parcels');
        final events = await realtime.events();
        final announced = events.first;
        await sql("UPDATE parcels SET status = 'sent'");
        expect(await outbox(), 1);
        while (await Reactions.deliver() > 0) {}
        expect(_decoded(await announced)['kind'], 'updated');
      },
    );

    test(
      'captures a change a reaction waits for while nobody follows the table',
      () async {
        final created = <CreatedRow<Parcel>>[];
        await followedRealtime();
        parcelTable.onCreated(created.add);
        await DatabaseCapability.migrate();
        await sql("INSERT INTO parcels (id, status) VALUES ('$_first', 'new')");
        await sql("UPDATE parcels SET status = 'paid'");
        expect(await outbox(), 1, reason: 'the insert alone has a reaction');
        while (await Reactions.deliver() > 0) {}
        expect(created, hasLength(1));
      },
    );

    test(
      'follows a table once the writes in flight when it started ended',
      () async {
        final realtime = await followedRealtime();
        await DatabaseCapability.migrate();
        final inserted = Completer<void>();
        final release = Completer<void>();
        final writing = DatabaseCapability.transaction(() async {
          await sql(
            "INSERT INTO parcels (id, status) VALUES ('$_first', 'new')",
          );
          inserted.complete();
          await release.future;
        });
        await inserted.future;
        var isFollowed = false;
        final following = realtime.follow().then((_) => isFollowed = true);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(
          isFollowed,
          isFalse,
          reason: 'the insert in flight read the sequence before the follow',
        );
        release.complete();
        await writing;
        await following;
        expect(isFollowed, isTrue);
      },
    );

    test(
      'keeps a followed table captured past its lease, and stops once nobody follows it',
      () async {
        Reactions.followFor(
          lease: const Duration(seconds: 2),
          renewal: const Duration(milliseconds: 300),
        );
        final realtime = await followedRealtime();
        await DatabaseCapability.migrate();
        final subscription = (await realtime.events()).listen((_) {});
        await Future<void>.delayed(const Duration(seconds: 3));
        await sql("INSERT INTO parcels (id, status) VALUES ('$_first', 'new')");
        expect(await outbox(), 1, reason: 'the renewals outlast the lease');
        await subscription.cancel();
        await Future<void>.delayed(const Duration(seconds: 4));
        await sql(
          "INSERT INTO parcels (id, status) VALUES ('$_second', 'new')",
        );
        expect(await outbox(), 1, reason: 'nobody follows parcels any more');
      },
    );

    test(
      'closes the followers of a table whose lease could not be extended',
      () async {
        Reactions.followFor(
          lease: const Duration(seconds: 2),
          renewal: const Duration(milliseconds: 300),
        );
        final realtime = await followedRealtime();
        await DatabaseCapability.migrate();
        final ended = Completer<void>();
        final subscription = (await realtime.events()).listen(
          (_) {},
          onDone: ended.complete,
        );
        addTearDown(subscription.cancel);
        final release = Completer<void>();
        final locking = DatabaseCapability.transaction(() async {
          await sql('ALTER SEQUENCE __follow_parcels__ INCREMENT 1');
          await release.future;
        });
        await ended.future.timeout(const Duration(seconds: 6));
        expect(
          log.entries.map((entry) => entry['message']),
          contains('follow lapsed'),
        );
        release.complete();
        await locking;
      },
    );

    RealtimeEvent updated({required String before, required String after}) => RealtimeEvent(
      topicId: 'parcels',
      data: jsonEncode({
        'change': 5,
        'kind': 'updated',
        'primaryKey': {'id': _first},
        'row': {'id': _first, 'status': after},
        'before': {'id': _first, 'status': before},
      }),
    );

    test(
      'sends a narrowed topic the rows its condition keeps, and left to one leaving it',
      () async {
        var reads = 0;
        final realtime = await _initialized(
          TableRealtime<Parcel, ParcelWhere>(
            name: 'parcels',
            table: 'parcels',
            key: 'id',
            primaryKey: const ['id'],
            read: (filter) async {
              reads++;
              return parcelTable.where(filter).one();
            },
            columns: ParcelWhere.new,
            isWholeTable: true,
          ),
        );
        await DatabaseCapability.migrate();
        await sql(
          "INSERT INTO parcels (id, status) VALUES ('$_first', 'paid')",
        );
        final fresh = realtime.topic().where((o) => o.status.eq('new'));
        final paid = realtime.topic().where((o) => o.status.eq('paid'));
        const nobody = Caller.anonymous;

        final left = await realtime.view(updated(before: 'new', after: 'paid'), nobody, fresh);
        final stayedOut = await realtime.view(
          updated(before: 'paid', after: 'paid'),
          nobody,
          fresh,
        );
        final event = updated(before: 'new', after: 'paid');
        final kept = await realtime.view(event, nobody, paid);
        final whole = await realtime.view(
          updated(before: 'new', after: 'paid'),
          nobody,
          realtime.topic(),
        );

        expect(_decoded(left!), {
          'change': 5,
          'kind': 'left',
          'primaryKey': {'id': _first},
        });
        expect(
          stayedOut,
          isNull,
          reason: 'the status did not change, so the row was not new before',
        );
        expect(_decoded(kept!)['row'], containsPair('status', 'paid'));
        expect(_decoded(whole!), isNot(contains('before')));
        expect(reads, 3, reason: 'the topic without condition reads nothing');
        await realtime.view(event, _anyone, paid);
        expect(reads, 3, reason: 'one condition reads once per event');
      },
    );

    test(
      'marks a gap among the kept events when the table starts being followed again',
      () async {
        final realtime = await _initialized(
          TableRealtime<Parcel, ParcelWhere>(
            name: 'kept-parcels',
            table: 'parcels',
            key: 'id',
            primaryKey: const ['id'],
            read: (filter) => parcelTable.where(filter).one(),
            columns: ParcelWhere.new,
            isWholeTable: true,
            replay: const Duration(minutes: 1),
          ),
        );
        TableClient<Parcel, ParcelId, ParcelWhere, ParcelUpdate, ParcelDraft>(
          schema: parcelTable.schema,
          read: parcelTable.read,
          write: parcelTable.write,
          columns: parcelTable.columns,
          updates: parcelTable.updates,
          announcer: realtime.announce,
        );
        await DatabaseCapability.migrate();
        final kept = <String>[];
        final subscription = RealtimeBus.current.events([realtime.topic()]).listen((event) => kept.add(event.id!));
        addTearDown(subscription.cancel);
        await realtime.announce(
          CreatedRow(id: 1, at: _placedAt, row: _parcel()),
        );
        await pumpEventQueue();

        await realtime.follow();

        expect(
          (await RealtimeBus.current.replay(
            family: 'kept-parcels',
            after: kept.single,
          )).isComplete,
          isFalse,
          reason: 'nobody followed parcels before, so changes were missed',
        );
        await realtime.announce(
          CreatedRow(
            id: 2,
            at: _placedAt,
            row: _parcel(id: _second),
          ),
        );
        await pumpEventQueue();
        await realtime.follow();
        expect(
          (await RealtimeBus.current.replay(
            family: 'kept-parcels',
            after: kept.last,
          )).isComplete,
          isTrue,
          reason: 'the table stayed followed',
        );
      },
    );

    test('refuses a where that holds no condition', () async {
      final topic = (await _byId()).topic();
      expect(() => topic.where((o) => o), throwsArgumentError);
    });

    test('follows a table already followed at once', () async {
      final realtime = await followedRealtime();
      await DatabaseCapability.migrate();
      final subscription = (await realtime.events()).listen((_) {});
      addTearDown(subscription.cancel);
      final release = Completer<void>();
      final writing = DatabaseCapability.transaction(() async {
        await sql("INSERT INTO parcels (id, status) VALUES ('$_first', 'new')");
        await release.future;
      });
      addTearDown(() async {
        release.complete();
        await writing;
      });
      await pumpEventQueue();
      await realtime.follow().timeout(const Duration(milliseconds: 200));
    });
  });
}
