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
import 'package:fiber_backend_services/src/database/table/condition/condition.dart' show compileCondition;
import 'package:test/test.dart';

import '../../models/everything.dart';
import '../../models/gen/capabilities/database.dart';

void _expectSql({required Filter<EverythingWhere> filter, required String text, required List<Object?> parameters}) {
  final where = filter(EverythingWhere());
  final conditions = where.conditions;
  final compiled = compileCondition(conditions.length == 1 ? conditions.single : Conjunction(conditions));
  expect(compiled.sql, text);
  expect(compiled.parameters, parameters);
}

void main() {
  group('Where', () {
    test(
      'puts every value in a parameter, never in the text',
      () => _expectSql(
        filter: (o) => o.name.eq("x'; drop table orders; --"),
        text: r'"name" = $1',
        parameters: ["x'; drop table orders; --"],
      ),
    );

    test(
      'joins conditions written in cascade with and',
      () => _expectSql(
        filter: (o) => o.name.eq('paid')..count.gte(10),
        text: r'("name" = $1 AND "count" >= $2)',
        parameters: ['paid', 10],
      ),
    );

    test(
      'groups the conditions of any with or',
      () => _expectSql(
        filter: (o) => o.name.eq('paid')..any((o) => o.count.gte(10)..note.isNull()),
        text: r'("name" = $1 AND ("count" >= $2 OR "note" IS NULL))',
        parameters: ['paid', 10],
      ),
    );

    test('turns equality with null into IS NULL', () {
      _expectSql(filter: (o) => o.note.eq(null), text: '"note" IS NULL', parameters: const []);
      _expectSql(filter: (o) => o.note.neq(null), text: '"note" IS NOT NULL', parameters: const []);
    });

    test('sends a value as its column writes it', () {
      _expectSql(filter: (o) => o.mood.eq(Mood.busy), text: r'"mood" = $1', parameters: ['busy']);
      _expectSql(
        filter: (o) => o.day.gte(DateTime.utc(2026, 10)),
        text: r'"day" >= $1',
        parameters: ['2026-10-01'],
      );
      _expectSql(
        filter: (o) => o.wait.lt(const Duration(minutes: 90)),
        text: r'"wait" < $1',
        parameters: ['5400.0 seconds'],
      );
    });

    test(
      'sends a list as one array parameter, and matches nothing when empty',
      () {
        _expectSql(
          filter: (o) => o.mood.isIn(Mood.values),
          text: r'"mood" = ANY($1)',
          parameters: [
            ['calm', 'busy'],
          ],
        );
        _expectSql(filter: (o) => o.name.isIn(const <String>[]), text: 'FALSE', parameters: const []);
      },
    );

    test('refuses a list longer than the bound, and an empty any', () {
      expect(
        () => _expectSql(
          filter: (o) => o.name.isIn(List.filled(Field.maxInValues + 1, 'x')),
          text: '',
          parameters: const [],
        ),
        throwsArgumentError,
      );
      expect(
        () => _expectSql(filter: (o) => o.any((o) => o), text: '', parameters: const []),
        throwsArgumentError,
      );
    });

    test(
      'escapes pattern characters in a prefix',
      () => _expectSql(
        filter: (o) => o.name.startsWith(r'50%_off\'),
        text: r""""name" LIKE $1 ESCAPE '\'""",
        parameters: [r'50\%\_off\\%'],
      ),
    );

    test('searches a text anywhere, with or without the case', () {
      _expectSql(
        filter: (o) => o.name.contains('a_b'),
        text: r""""name" LIKE $1 ESCAPE '\'""",
        parameters: [r'%a\_b%'],
      );
      _expectSql(
        filter: (o) => o.note.containsIgnoringCase('Gift'),
        text: r""""note" ILIKE $1 ESCAPE '\'""",
        parameters: ['%Gift%'],
      );
      _expectSql(
        filter: (o) => o.note.startsWith('re'),
        text: r""""note" LIKE $1 ESCAPE '\'""",
        parameters: ['re%'],
      );
    });

    test('negates one condition, or all of a cascade together', () {
      _expectSql(
        filter: (o) => o.not((o) => o.name.eq('x')),
        text: r'("name" = $1) IS NOT TRUE',
        parameters: ['x'],
      );
      _expectSql(
        filter: (o) => o.not((o) => o.name.eq('x')..count.gte(2)),
        text: r'(("name" = $1 AND "count" >= $2)) IS NOT TRUE',
        parameters: ['x', 2],
      );
      expect(
        () => _expectSql(filter: (o) => o.not((o) => o), text: '', parameters: const []),
        throwsArgumentError,
      );
    });

    test(
      'refuses a list of array values longer than the bound',
      () => expect(
        () => _expectSql(
          filter: (o) => o.tags.hasAny(List.filled(Field.maxInValues + 1, 'x')),
          text: '',
          parameters: const [],
        ),
        throwsArgumentError,
      ),
    );
  });

  test('gives each column the conditions its type allows, and no other', () {
    final o = EverythingWhere();
    final equality = <Object>[o.id, o.flag, o.mood, o.bytes, o.address, o.bits];
    final ordered = <Object>[
      o.count,
      o.ratio,
      o.price,
      o.day,
      o.clock,
      o.at,
      o.wait,
    ];
    final opaque = <Object>[
      o.list,
      o.spot,
      o.home,
    ];
    for (final column in equality) {
      expect(column, isA<Field<EverythingWhere, Object?>>());
      expect(column, isNot(isA<OrderedField<EverythingWhere, Object?>>()));
    }
    for (final column in ordered) {
      expect(column, isA<OrderedField<EverythingWhere, Object?>>());
    }
    expect(o.name, isA<TextField<EverythingWhere, String>>());
    expect(o.note, isA<NullableTextField<EverythingWhere, String>>());
    expect(o.createdAt, isA<OrderedField<EverythingWhere, DateTime>>());
    expect(
      o.createdAt,
      isNot(isA<NullableOrderedField<EverythingWhere, DateTime>>()),
      reason: 'a column with a default refuses null, so it has no isNull',
    );
    expect(o.ownerId, isA<NullableField<EverythingWhere, String>>());
    expect(o.id, isA<Field<EverythingWhere, EverythingId>>());
    for (final column in opaque) {
      expect(column, isA<OpaqueField<EverythingWhere>>());
    }
    expect(o.tags, isA<ArrayField<EverythingWhere, String>>());
    expect(o.payload, isA<JsonField<EverythingWhere, Object?>>());
    expect(o.document, isA<JsonField<EverythingWhere, Object?>>());
    expect(o.moods, isA<ArrayField<EverythingWhere, Mood>>());
  });
}
