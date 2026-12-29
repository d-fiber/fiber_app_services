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

/// The build hook of `fiber_backend_services`, which hands the Dart build the compiled
/// library of the engine for the target of the build.
///
/// The package carries the library of each target it supports in
/// `native/prebuilt/<target>/`, beside a `manifest.json` that pins its
/// SHA-256 (`package:fiber_backend_services/src/engine/prebuilt.dart`). The hook takes the one of
/// the target from the disk and checks it: a machine that builds a project,
/// a production image included, needs neither Rust, nor the network, nor
/// access to the source of the engine. It never downloads and never
/// compiles on its own.
///
/// A person working on the engine turns the other mode on explicitly, in
/// the `pubspec.yaml` of the package they run, with the path of a local
/// clone of `d-fiber/fiber_scribe_core`:
///
/// ```yaml
/// hooks:
///   user_defines:
///     fiber_backend_services:
///       source: ../../core
/// ```
///
/// The hook then compiles that clone with cargo, in release, into the
/// shared output directory of the hook, where cargo keeps its work from one
/// build to the next, and names every source of the crates so that Dart
/// runs it again when one of them changes (`package:fiber_backend_services/src/engine/source_build.dart`).
/// The switch is a user-define rather than a variable of the environment
/// because Dart hands a hook only a few variables of its own choosing.
library;

import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:fiber_backend_services/src/engine/prebuilt.dart';
import 'package:fiber_backend_services/src/engine/source_build.dart';
import 'package:hooks/hooks.dart';

/// Adds the library for the target of the build as the code asset of
/// `package:fiber_backend_services/src/engine/native.dart`.
void main(List<String> arguments) async {
  await build(arguments, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final code = input.config.code;
    final source = input.userDefines.path('source');
    final File library;
    if (source != null) {
      final triple = rustTarget(code.targetOS, code.targetArchitecture);
      final fileName = code.targetOS.dylibFileName('engine_ffi');
      final clone = source.path.endsWith('/') ? source : Uri.directory(source.toFilePath());
      library = await compileFromSource(
        clone,
        cargo: findCargo(Platform.environment),
        triple: triple,
        targetDirectory: input.outputDirectoryShared.resolve('cargo/'),
        fileName: fileName,
      );
      output.dependencies.addAll(engineSources(clone));
    } else {
      final prebuilt = Directory.fromUri(input.packageRoot.resolve('native/prebuilt/'));
      final target = prebuiltTarget(code.targetOS, code.targetArchitecture);
      library = prebuiltLibrary(prebuilt, target: target);
      output.dependencies.addAll([
        library.uri,
        input.packageRoot.resolve('native/prebuilt/$target/manifest.json'),
      ]);
    }
    output.assets.code.add(
      CodeAsset(
        package: input.packageName,
        name: 'src/engine/native.dart',
        linkMode: DynamicLoadingBundled(),
        file: library.uri,
      ),
    );
  });
}
