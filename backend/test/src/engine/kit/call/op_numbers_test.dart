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

import 'package:test/test.dart';

final RegExp dartOperation = RegExp(
  r'^\s*/// `([A-Z0-9_]+)`\.\n\s*static const int \w+ = (0x[0-9A-Fa-f]+);',
  multiLine: true,
);

List<String> dartOperations() {
  final found = <String>[];
  final files = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where(
        (file) => file.path.endsWith('.dart'),
      );
  for (final file in files) {
    for (final match in dartOperation.allMatches(file.readAsStringSync())) {
      found.add('${match.group(1)} 0x${int.parse(match.group(2)!).toRadixString(16)}');
    }
  }
  return found;
}

List<String> contractOperations() {
  final manifest = jsonDecode(File('native/ops.json').readAsStringSync()) as Map<String, Object?>;
  final operations = manifest['operations']! as List<Object?>;
  return [
    for (final operation in operations.cast<Map<String, Object?>>())
      '${operation['name']} 0x${(operation['number']! as int).toRadixString(16)}',
  ];
}

void main() {
  test(
    'every operation number of the binding is the one the contract gives its name',
    () {
      final contract = contractOperations();

      final dart = dartOperations();

      expect(dart, hasLength(greaterThan(150)));
      expect(dart.where((operation) => !contract.contains(operation)), isEmpty);
    },
  );
}
