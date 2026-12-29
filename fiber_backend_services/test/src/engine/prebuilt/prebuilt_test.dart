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
import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:crypto/crypto.dart';
import 'package:fiber_backend_services/src/engine/prebuilt.dart';
import 'package:test/test.dart';

void main() {
  const name = 'libengine_ffi.so';
  final library = utf8.encode('the compiled engine');
  final librarySum = sha256.convert(library).toString();
  late Directory prebuilt;

  setUp(() async {
    prebuilt = await Directory.systemTemp.createTemp('prebuilt_');
    addTearDown(() => prebuilt.delete(recursive: true));
  });

  void carry({required String target, String? sum, List<int>? bytes}) {
    final folder = Directory('${prebuilt.path}/$target')..createSync();
    File('${folder.path}/$name').writeAsBytesSync(bytes ?? library);
    File('${folder.path}/manifest.json').writeAsStringSync(
      jsonEncode({'file': name, 'sha256': sum ?? librarySum, 'triple': 'x86_64-unknown-linux-gnu'}),
    );
  }

  group('prebuiltTarget', () {
    test('names the folder of each system the engine ships for', () {
      final targets = [
        prebuiltTarget(os: OS.linux, architecture: Architecture.x64),
        prebuiltTarget(os: OS.linux, architecture: Architecture.arm64),
        prebuiltTarget(os: OS.macOS, architecture: Architecture.arm64),
        prebuiltTarget(os: OS.macOS, architecture: Architecture.x64),
        prebuiltTarget(os: OS.windows, architecture: Architecture.x64),
      ];

      expect(targets, ['linux-x64', 'linux-arm64', 'macos-arm64', 'macos-x64', 'windows-x64']);
    });

    test(
      'refuses a system the engine is not built for, naming it',
      () => expect(
        () => prebuiltTarget(os: OS.android, architecture: Architecture.arm64),
        throwsA(isA<PrebuiltError>().having((error) => error.message, 'message', contains('android'))),
      ),
    );
  });

  group(
    'rustTarget',
    () => test('names the Rust target the source mode builds for', () {
      final triples = [
        rustTarget(os: OS.linux, architecture: Architecture.x64),
        rustTarget(os: OS.macOS, architecture: Architecture.arm64),
        rustTarget(os: OS.windows, architecture: Architecture.x64),
      ];

      expect(triples, ['x86_64-unknown-linux-gnu', 'aarch64-apple-darwin', 'x86_64-pc-windows-gnu']);
    }),
  );

  group('prebuiltLibrary', () {
    test('hands the library of a target whose SHA-256 matches its manifest', () {
      carry(target: 'linux-x64');

      final found = prebuiltLibrary(prebuilt: prebuilt, target: 'linux-x64');

      expect(found.readAsBytesSync(), library);
    });

    test('refuses a library whose bytes do not match its manifest, naming both sums', () {
      carry(target: 'linux-x64', bytes: utf8.encode('changed by hand'));

      expect(
        () => prebuiltLibrary(prebuilt: prebuilt, target: 'linux-x64'),
        throwsA(
          isA<PrebuiltError>().having(
            (error) => error.message,
            'message',
            allOf(contains(librarySum), contains('linux-x64')),
          ),
        ),
      );
    });

    test('refuses a manifest whose SHA-256 is another', () {
      carry(target: 'linux-x64', sum: '0' * 64);

      expect(() => prebuiltLibrary(prebuilt: prebuilt, target: 'linux-x64'), throwsA(isA<PrebuiltError>()));
    });

    test('refuses a target the package does not carry, naming those it carries', () {
      carry(target: 'linux-x64');
      carry(target: 'macos-arm64');

      expect(
        () => prebuiltLibrary(prebuilt: prebuilt, target: 'linux-riscv64'),
        throwsA(
          isA<PrebuiltError>().having(
            (error) => error.message,
            'message',
            'the engine has no compiled library for linux-riscv64; this package carries linux-x64, macos-arm64',
          ),
        ),
      );
    });

    test('says the package carries none when it has no prebuilt folder', () {
      final missing = Directory('${prebuilt.path}/missing');

      expect(
        () => prebuiltLibrary(prebuilt: missing, target: 'linux-x64'),
        throwsA(isA<PrebuiltError>().having((error) => error.message, 'message', endsWith('carries none'))),
      );
    });
  });

  group(
    'the libraries the package carries',
    () => test('hold one per target, named as the build names a library of its system', () {
      final systems = {
        'linux-x64': OS.linux,
        'linux-arm64': OS.linux,
        'macos-arm64': OS.macOS,
        'macos-x64': OS.macOS,
        'windows-x64': OS.windows,
      };
      final carried = Directory('native/prebuilt');

      final names = systems.keys
          .map((target) => prebuiltLibrary(prebuilt: carried, target: target).uri.pathSegments.last)
          .toList();

      expect(names, systems.values.map((os) => os.dylibFileName('engine_ffi')).toList());
    }),
  );
}
