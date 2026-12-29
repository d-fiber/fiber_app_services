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

import 'package:fiber_backend_services/src/engine/kit.dart';
import 'package:test/test.dart';

void main() {
  test('reads the 31 types of file and the staging prefix once', () {
    // Arrange
    final types = bucketFileTypes;

    // Act
    final png = types.first;
    final binary = types.last;

    // Assert
    expect(types, hasLength(31));
    expect(png.name, 'png');
    expect(png.contentType, 'image/png');
    expect(png.extensions, ['png']);
    expect(png.family, 0);
    expect(png.isShownInline, isTrue);
    expect(binary.name, 'binary');
    expect(binary.extensions, isEmpty);
    expect(binary.isShownInline, isFalse);
    expect(uploadStagingPrefix, '.uploads/');
  });

  test('stops a step on an empty listing that is not complete', () {
    // Arrange
    const lasts = [null, 'k'];

    // Act
    final stop = reconcileRange(isComplete: false, last: lasts[0]);
    final read = reconcileRange(isComplete: false, last: lasts[1]);
    final whole = reconcileRange(isComplete: true, last: lasts[1]);

    // Assert
    expect(stop, isA<ReconcileStop>());
    expect((read as ReconcileRead).end, 'k');
    expect((whole as ReconcileRead).end, isNull);
  });

  test('reports orphans and missing rows by their places', () {
    // Arrange
    const listed = [
      ListedKey(key: 'a', modifiedUs: 0),
      ListedKey(key: 'b', modifiedUs: 50),
      ListedKey(key: '.uploads/x', modifiedUs: 0),
      ListedKey(key: 'd', modifiedUs: 0),
    ];
    const rows = [IndexedKey(key: 'a', bucket: 1, updatedUs: 0), IndexedKey(key: 'c', bucket: 0, updatedUs: 0)];

    // Act
    final step = reconcileSlice(bucket: 0, limit: 2, end: 'z', cutoffUs: 10, listed: listed, rows: rows);

    // Assert
    expect(step.orphans, [0]);
    expect(step.missing, [1]);
    expect(step.next, 'c');
  });

  test('removes each orphan once and asks for the index check when no row was read', () {
    // Arrange
    const keys = ['a', 'b', 'a', '.uploads/1', 'c'];
    const rows = [IndexedKey(key: 'b', bucket: 0, updatedUs: 0), IndexedKey(key: 'c', bucket: 1, updatedUs: 0)];

    // Act
    final found = removableOrphans(bucket: 0, keys: keys, rows: rows);
    final unchecked = removableOrphans(bucket: 0, keys: const ['a'], rows: const []);

    // Assert
    expect(found.places, [0, 4]);
    expect(found.isIndexChecked, isFalse);
    expect(unchecked.isIndexChecked, isTrue);
  });
}
