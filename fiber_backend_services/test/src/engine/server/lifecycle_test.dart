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

@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import '../../support/executable.dart';

void main() {
  late String scenarios;

  setUpAll(() async => scenarios = await buildExecutable('test/src/engine/support/scenarios.dart'));

  test(
    'every call after the shutdown is refused without touching freed memory',
    () async {
      final run = await _scenario(executable: scenarios, name: 'after-shutdown');
      expect(run.exitCode, 0, reason: run.errors);
      expect(
        run.lines,
        unorderedEquals([
          'closed twice',
          'respond unknown',
          'add EngineClosedError',
          'send unknown',
          'metrics StateError',
          'address StateError',
        ]),
      );
    },
  );

  test(
    'a route that throws outside a guarded zone leaves the server serving',
    () async {
      final run = await _scenario(executable: scenarios, name: 'route-throws');
      expect(run.exitCode, 0, reason: run.errors);
      expect(run.lines, ['status 500', 'status 500']);
      expect(run.errors, contains('Bad state: the route failed'));
    },
  );
}

/// How a scenario ended: its exit code, the lines it wrote and its errors.
final class _Run {
  final int exitCode;
  final List<String> lines;
  final String errors;

  const _Run({required this.exitCode, required this.lines, required this.errors});
}

Future<_Run> _scenario({required String executable, required String name}) async {
  final run = await Process.run(
    executable,
    [name],
    environment: {'MallocScribble': '1', 'MALLOC_PERTURB_': '85'},
  );
  final lines = const LineSplitter().convert(run.stdout as String).where((line) => line.isNotEmpty).toList();
  return _Run(exitCode: run.exitCode, lines: lines, errors: run.stderr as String);
}
