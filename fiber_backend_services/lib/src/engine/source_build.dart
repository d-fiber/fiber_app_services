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

/// The build of the engine from a local clone of `d-fiber/fiber_scribe_core`,
/// the mode a person working on the engine and on scribe at once turns on.
library;

import 'dart:io';

import 'package:fiber_backend_services/src/engine/prebuilt.dart';

/// The crate of the workspace that holds the C interface Dart loads.
const engineCrate = 'engine-ffi';

/// The crates of the workspace whose sources make the library, each a
/// folder at the root of the clone.
const engineCrates = ['engine', 'host', 'kit', 'services', 'ffi'];

/// Compiles the library of the engine for [triple] in the clone at [source]
/// with [cargo], into [targetDirectory], and returns the file it wrote,
/// named [fileName].
///
/// Cargo runs from the root of the clone, so that its `rust-toolchain.toml`
/// picks the compiler and a `.cargo/config.toml` of the package being built
/// cannot add its own flags or linker to the engine. The build is in
/// release and `--locked`, as a release of the engine is.
///
/// Throws a [PrebuiltError] when [source] holds no cargo workspace with the
/// crate `ffi/`, or when cargo fails, with what it wrote on its standard
/// error.
///
/// ```dart
/// await compileFromSource(
///   source: Uri.directory('/work/fiber_scribe_core'),
///   cargo: 'cargo',
///   triple: 'aarch64-apple-darwin',
///   targetDirectory: Uri.directory('/tmp/cargo'),
///   fileName: 'libengine_ffi.dylib',
/// );
/// ```
Future<File> compileFromSource({
  required Uri source,
  required String cargo,
  required String triple,
  required Uri targetDirectory,
  required String fileName,
}) async {
  final manifest = File.fromUri(source.resolve('Cargo.toml'));
  if (!manifest.existsSync() || !File.fromUri(source.resolve('ffi/Cargo.toml')).existsSync()) {
    throw PrebuiltError(
      'the source of the engine at ${source.toFilePath()} is not a clone of '
      'fiber_scribe_core: it has no Cargo.toml with the crate ffi/',
    );
  }
  final ProcessResult result;
  try {
    result = await Process.run(
      cargo,
      [
        'build',
        '--release',
        '--locked',
        '--package',
        engineCrate,
        '--manifest-path',
        manifest.path,
        '--target-dir',
        targetDirectory.toFilePath(),
        '--target',
        triple,
      ],
      workingDirectory: source.toFilePath(),
    );
  } on ProcessException catch (error) {
    throw PrebuiltError('cargo could not start to build the engine: ${error.message}');
  }
  if (result.exitCode != 0) {
    throw PrebuiltError('cargo could not build the engine:\n${result.stderr}');
  }
  return File.fromUri(targetDirectory.resolve('$triple/release/$fileName'));
}

/// Every file of the clone at [source] whose change changes the library:
/// the manifests, the lock file, and the sources of the crates it is built
/// from.
List<Uri> engineSources(Uri source) => [
  source.resolve('Cargo.toml'),
  source.resolve('Cargo.lock'),
  source.resolve('rust-toolchain.toml'),
  for (final crate in engineCrates) ...[
    source.resolve('$crate/Cargo.toml'),
    for (final entity in Directory.fromUri(source.resolve('$crate/src/')).listSync(recursive: true))
      if (entity is File && entity.path.endsWith('.rs')) entity.uri,
  ],
];

/// The command of cargo, found in `$HOME/.cargo/bin`, where rustup installs
/// it, then on the path of [environment].
///
/// A hook does not run in a login shell, and Dart hands it a few variables
/// only, `HOME` and `PATH` among them, so neither `CARGO` nor `CARGO_HOME`
/// reaches it.
String findCargo(Map<String, String> environment) {
  final name = Platform.isWindows ? 'cargo.exe' : 'cargo';
  if (environment['HOME'] ?? environment['USERPROFILE'] case final home?) {
    final candidate = File('$home/.cargo/bin/$name');
    if (candidate.existsSync()) return candidate.path;
  }
  return name;
}
