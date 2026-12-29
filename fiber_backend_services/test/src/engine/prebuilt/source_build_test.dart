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

import 'package:fiber_backend_services/src/engine/prebuilt.dart';
import 'package:fiber_backend_services/src/engine/source_build.dart';
import 'package:test/test.dart';

void _clone(Directory folder) {
  File('${folder.path}/Cargo.toml').writeAsStringSync('[workspace]\n');
  File('${folder.path}/ffi/Cargo.toml')
    ..createSync(recursive: true)
    ..writeAsStringSync('[package]\n');
}

String _cargo({required Directory folder, String? error}) {
  final script = File('${folder.path}/cargo')
    ..writeAsStringSync(
      error != null
          ? '#!/bin/sh\necho "$error" >&2\nexit 101\n'
          : '#!/bin/sh\n'
                'echo "\$PWD" > "${folder.path}/calls.txt"\n'
                'echo "\$@" >> "${folder.path}/calls.txt"\n'
                'while [ "\$1" != "--target-dir" ]; do shift; done\n'
                'dir="\$2"; shift 2; triple="\$2"\n'
                'mkdir -p "\$dir/\$triple/release"\n'
                'echo engine > "\$dir/\$triple/release/libengine_ffi.so"\n',
    );
  Process.runSync('chmod', ['+x', script.path]);
  return script.path;
}

void main() {
  late Directory work;

  setUp(() async {
    work = await Directory.systemTemp.createTemp('source_build_');
    addTearDown(() => work.delete(recursive: true));
  });

  test('compiles the crate ffi of the clone, from its root, in release and locked', () async {
    final clone = Directory('${work.path}/clone')..createSync();
    _clone(clone);
    final cargo = _cargo(folder: work);
    final target = Uri.directory('${work.path}/target');

    final library = await compileFromSource(
      source: Uri.directory(clone.path),
      cargo: cargo,
      triple: 'x86_64-unknown-linux-gnu',
      targetDirectory: target,
      fileName: 'libengine_ffi.so',
    );

    final calls = File('${work.path}/calls.txt').readAsLinesSync();
    expect(Directory(calls.first).resolveSymbolicLinksSync(), clone.resolveSymbolicLinksSync());
    expect(
      calls.last,
      'build --release --locked --package engine-ffi --manifest-path ${clone.path}/Cargo.toml '
      '--target-dir ${target.toFilePath()} --target x86_64-unknown-linux-gnu',
    );
    expect(library.readAsStringSync(), 'engine\n');
  });

  test('refuses a folder that is not a clone of fiber_scribe_core, without running cargo', () {
    final folder = Directory('${work.path}/other')..createSync();
    final cargo = _cargo(folder: work);

    expect(
      compileFromSource(
        source: Uri.directory(folder.path),
        cargo: cargo,
        triple: 'x86_64-unknown-linux-gnu',
        targetDirectory: Uri.directory('${work.path}/target'),
        fileName: 'libengine_ffi.so',
      ),
      throwsA(
        isA<PrebuiltError>().having((error) => error.message, 'message', contains('not a clone of fiber_scribe_core')),
      ),
    );
    expect(File('${work.path}/calls.txt').existsSync(), isFalse);
  });

  test('reports what cargo wrote when the build fails', () {
    final clone = Directory('${work.path}/clone')..createSync();
    _clone(clone);
    final cargo = _cargo(folder: work, error: 'error[E0425]: cannot find value');

    expect(
      compileFromSource(
        source: Uri.directory(clone.path),
        cargo: cargo,
        triple: 'x86_64-unknown-linux-gnu',
        targetDirectory: Uri.directory('${work.path}/target'),
        fileName: 'libengine_ffi.so',
      ),
      throwsA(
        isA<PrebuiltError>().having((error) => error.message, 'message', contains('error[E0425]')),
      ),
    );
  });
}
