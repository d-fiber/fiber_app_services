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

import 'dart:typed_data';

import 'package:fiber_backend_services/fiber_backend_services.dart';
import 'package:fiber_backend_services/testing.dart';
import 'package:services_example_services/gen/capabilities/bucket.dart';
import 'package:services_example_services/gen/capabilities/database.dart';
import 'package:services_example_services/gen/services.dart';

import '../support/services.dart';

/// A PNG of one transparent pixel.
final Uint8List _png = _bytes(
  '89504e470d0a1a0a0000000d49484452000000010000000108060000001f15c489'
  '0000000b4944415478da636000020000050001e9fadcd8'
  '0000000049454e44ae426082',
);

/// The bytes [hex] writes, two digits each.
Uint8List _bytes(String hex) => Uint8List.fromList([
  for (var i = 0; i < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16),
]);

void main() {
  useExampleServices();

  late Todo todo;

  setUp(() async {
    await Database.unscopedSql(const System.trusted('test:attachments'), 'DELETE FROM todos');
    todo = await Services.todos.todo.add('Scan the receipt');
  });

  group('attach', () {
    test('stores a PNG as the attachment of the todo', () async {
      // Act
      final result = await Services.attachments.attachment.attach(id: todo.id, bytes: _png, filename: 'receipt.png');

      // Assert
      expect(result, isA<Stored>());
      final listed = await Bucket.attachments.list(arguments: const [], request: PageRequest(offset: 0, size: 100));
      expect(listed.items.map((object) => object.key.value), contains('todos/${todo.id}/attachment'));
    });

    test('refuses a file of a type the bucket does not take', () async {
      // Act
      final result = await Services.attachments.attachment.attach(
        id: todo.id,
        bytes: Uint8List.fromList('plain text'.codeUnits),
        filename: 'receipt.txt',
      );

      // Assert
      expect(result, isNot(isA<Stored>()));
    });
  });

  group('link', () {
    test('signs a link to the attachment', () async {
      // Arrange
      await Services.attachments.attachment.attach(id: todo.id, bytes: _png, filename: 'receipt.png');

      // Act
      final link = await Services.attachments.attachment.link(id: todo.id);

      // Assert
      expect(link.path, endsWith('todos/${todo.id}/attachment'));
      expect(link.queryParameters, isNotEmpty);
    });
  });

  group('detach', () {
    test('removes the attachment of the todo', () async {
      // Arrange
      await Services.attachments.attachment.attach(id: todo.id, bytes: _png, filename: 'receipt.png');

      // Act
      await Services.attachments.attachment.detach(todo.id);

      // Assert
      final listed = await Bucket.attachments.list(arguments: const [], request: PageRequest(offset: 0, size: 100));
      expect(listed.items.map((object) => object.key.value), isNot(contains('todos/${todo.id}/attachment')));
    });
  });
}
