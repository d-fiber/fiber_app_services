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

/// The compiled libraries of the engine this package carries, one per
/// target in `native/prebuilt/<target>/`, each beside a `manifest.json`
/// that pins its SHA-256.
///
/// `deliver/prebuilt.sh` of `d-fiber/fiber_scribe_core` builds them and
/// commits them here; the build hook takes the one of its target from the
/// disk and checks it, and never downloads nor compiles anything.
library;

import 'dart:convert';
import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:crypto/crypto.dart';

/// The failure of the engine library of a build, whose message the build
/// prints.
final class PrebuiltError implements Exception {
  /// What went wrong.
  final String message;

  /// A failure saying [message].
  const PrebuiltError(this.message);

  @override
  String toString() => message;
}

/// The name of the folder of [os] on [architecture] under
/// `native/prebuilt/`, such as `macos-arm64`.
///
/// Throws a [PrebuiltError] for a system the engine is not built for, which
/// stops the build rather than handing over a library of another target.
///
/// ```dart
/// prebuiltTarget(os: OS.linux, architecture: Architecture.x64); // linux-x64
/// ```
String prebuiltTarget({required OS os, required Architecture architecture}) {
  final cpu = switch (architecture) {
    Architecture.arm64 => 'arm64',
    Architecture.x64 => 'x64',
    _ => throw PrebuiltError('the engine is not built for $os on $architecture'),
  };
  final system = switch (os) {
    OS.macOS => 'macos',
    OS.linux => 'linux',
    OS.windows => 'windows',
    _ => throw PrebuiltError('the engine is not built for $os on $architecture'),
  };
  return '$system-$cpu';
}

/// The Rust target triple of [os] on [architecture], which the source mode
/// hands to cargo.
///
/// ```dart
/// rustTarget(os: OS.macOS, architecture: Architecture.arm64); // aarch64-apple-darwin
/// ```
String rustTarget({required OS os, required Architecture architecture}) {
  final cpu = switch (architecture) {
    Architecture.arm64 => 'aarch64',
    Architecture.x64 => 'x86_64',
    _ => throw PrebuiltError('the engine is not built for $os on $architecture'),
  };
  return switch (os) {
    OS.macOS => '$cpu-apple-darwin',
    OS.linux => '$cpu-unknown-linux-gnu',
    OS.windows => '$cpu-pc-windows-gnu',
    _ => throw PrebuiltError('the engine is not built for $os on $architecture'),
  };
}

/// The library of [target] under the folder [prebuilt], once its bytes
/// match the SHA-256 and the name its `manifest.json` gives.
///
/// Throws a [PrebuiltError] naming the targets the package carries when it
/// has none for [target], and naming both sums when the file does not
/// match its manifest, so that a library changed by hand or cut short
/// never loads.
///
/// ```dart
/// final library = prebuiltLibrary(prebuilt: Directory('native/prebuilt'), target: 'linux-x64');
/// ```
File prebuiltLibrary({required Directory prebuilt, required String target}) {
  final folder = Directory('${prebuilt.path}/$target');
  final manifestFile = File('${folder.path}/manifest.json');
  if (!manifestFile.existsSync()) {
    final carried = [
      if (prebuilt.existsSync())
        for (final entity in prebuilt.listSync())
          if (entity is Directory && File('${entity.path}/manifest.json').existsSync())
            entity.uri.pathSegments.where((segment) => segment.isNotEmpty).last,
    ]..sort();
    throw PrebuiltError(
      'the engine has no compiled library for $target; '
      'this package carries ${carried.isEmpty ? 'none' : carried.join(', ')}',
    );
  }
  final manifest = jsonDecode(manifestFile.readAsStringSync()) as Map<String, Object?>;
  final name = manifest['file'] as String?;
  final expected = manifest['sha256'] as String?;
  if (name == null || expected == null) {
    throw PrebuiltError('the manifest of the engine for $target names no file or no SHA-256');
  }
  final library = File('${folder.path}/$name');
  if (!library.existsSync()) {
    throw PrebuiltError('the engine for $target is missing: ${library.path}');
  }
  final actual = sha256.convert(library.readAsBytesSync()).toString();
  if (actual != expected) {
    throw PrebuiltError(
      'the engine for $target hashes to $actual, not to the $expected its manifest pins',
    );
  }
  return library;
}
