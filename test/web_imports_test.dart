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

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:flutter_test/flutter_test.dart';

/// The `dart.library.*` a web build of a Flutter app has.
const List<String> _webLibraries = [
  'dart.library.html',
  'dart.library.js',
  'dart.library.js_interop',
  'dart.library.js_interop_unsafe',
  'dart.library.js_util',
  'dart.library.ui',
  'dart.library.ui_web',
];

/// The libraries the generated `services.g.dart` imports from this package.
const List<String> _generatedImports = [
  'package:fiber_app_services/fiber_app_services.dart',
  'package:fiber_app_services/generated.dart',
  'package:fiber_app_services/testing.dart',
];

/// The folder of each package, read from the package config of this one.
Map<String, Uri> _packageRoots() {
  final config = File('.dart_tool/package_config.json').absolute;
  final json = jsonDecode(config.readAsStringSync()) as Map<String, Object?>;
  final packages = json['packages']! as List<Object?>;
  return {
    for (final package in packages.cast<Map<String, Object?>>())
      package['name']! as String: config.uri
          .resolve(_asFolder(package['rootUri']! as String))
          .resolve(_asFolder(package['packageUri']! as String)),
  };
}

/// [path] with the trailing slash of a folder.
String _asFolder(String path) => path.endsWith('/') ? path : '$path/';

/// The file of [library], a `package:` or `file:` URI.
File _fileOf({required Uri library, required Map<String, Uri> roots}) {
  if (library.scheme != 'package') return File.fromUri(library);
  final segments = library.pathSegments;
  return File.fromUri(roots[segments.first]!.resolve(segments.skip(1).join('/')));
}

/// The URI a directive imports on the web: the first configuration a web
/// build has, or its own URI.
String _webUriOf(NamespaceDirective directive) {
  for (final configuration in directive.configurations) {
    final name = configuration.name.tokens.map((token) => token.lexeme).join();
    final isWanted = (configuration.value?.stringValue ?? 'true') == 'true';
    if (_webLibraries.contains(name) == isWanted) return configuration.uri.stringValue!;
  }
  return directive.uri.stringValue!;
}

/// The chain of imports from one of [entries] to `dart:ffi` on the web,
/// empty when there is none.
List<Uri> _chainToFfi(List<String> entries) {
  final roots = _packageRoots();
  final cameFrom = <Uri, Uri?>{for (final entry in entries) Uri.parse(entry): null};
  final pending = [...cameFrom.keys];
  while (pending.isNotEmpty) {
    final library = pending.removeLast();
    final source = _fileOf(library: library, roots: roots).readAsStringSync();
    final unit = parseString(content: source, throwIfDiagnostics: false).unit;
    for (final directive in unit.directives.whereType<NamespaceDirective>()) {
      final imported = library.resolve(_webUriOf(directive));
      if (imported.toString() == 'dart:ffi') {
        final chain = [imported];
        Uri? link = library;
        while (link != null) {
          chain.insert(0, link);
          link = cameFrom[link];
        }
        return chain;
      }
      if (imported.scheme == 'dart' || cameFrom.containsKey(imported)) continue;
      cameFrom[imported] = library;
      pending.add(imported);
    }
  }
  return const [];
}

void main() {
  test('what the generated services import builds for the web, without dart:ffi', () {
    // Arrange
    const entries = _generatedImports;

    // Act
    final chain = _chainToFfi(entries);

    // Assert
    expect(chain, isEmpty, reason: chain.join('\n-> '));
  });
}
