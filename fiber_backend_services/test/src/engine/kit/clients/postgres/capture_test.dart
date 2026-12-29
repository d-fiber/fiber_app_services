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

void main() {
  test('writes the capture of a table with its numeric columns as text', () {
    final capture = CaptureSql(
      schema: 'public',
      table: 'order_lines',
      textColumns: ['total'],
      operations: {CapturedOperation.insert, CapturedOperation.update},
      followed: {CapturedOperation.update},
    );
    expect(capture.function, '__trigger_order_lines__');
    expect(capture.followSequence, '__follow_order_lines__');
    expect(capture.rowType, 1 | 4 | 16);
    expect(
      capture.source,
      contains("IF TG_OP IN ('UPDATE') AND (SELECT s.last_value FROM "),
    );
    expect(
      capture.source,
      contains(
        "old_row := to_jsonb(OLD) || jsonb_build_object('total', "
        'OLD."total"::text)',
      ),
    );
    expect(
      capture.createFunction,
      startsWith(
        'CREATE OR REPLACE FUNCTION "public"."__trigger_order_lines__"()',
      ),
    );
    expect(
      capture.createTrigger,
      'CREATE TRIGGER __trigger_row__ AFTER INSERT OR UPDATE ON '
      '"public"."order_lines" FOR EACH ROW EXECUTE FUNCTION '
      '"public"."__trigger_order_lines__"()',
    );
  });

  test(
    'throws an ArgumentError for a table that is not an identifier',
    () => expect(
      () => CaptureSql(
        schema: 'public',
        table: 'Orders',
        textColumns: const [],
        operations: {CapturedOperation.delete},
        followed: const {},
      ),
      throwsArgumentError,
    ),
  );
}
