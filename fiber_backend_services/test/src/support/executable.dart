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

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// Compiles [target] with `dart build cli` into a folder deleted after the
/// suite, and returns the path of its executable.
///
/// Call it from `setUpAll`. A test never starts `dart run` in this package:
/// each `dart run` points `.dart_tool/native_assets.yaml` at a copy of the
/// engine it deletes when it exits, and the suites the runner compiles from
/// source after that would find no engine to load.
Future<String> buildExecutable(String target) async {
  final output = await Directory.systemTemp.createTemp('build');
  addTearDown(() => output.delete(recursive: true));
  final build = await Process.run(Platform.resolvedExecutable, ['build', 'cli', '-t', target, '-o', output.path]);
  expect(build.exitCode, 0, reason: '${build.stdout}\n${build.stderr}');
  return p.join(output.path, 'bundle', 'bin', p.basenameWithoutExtension(target));
}
