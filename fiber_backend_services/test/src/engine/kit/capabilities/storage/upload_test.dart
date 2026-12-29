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
  test('reads the bounds of an upload from the kit', () {
    expect(uploadChunkBytes, 8 * 1024 * 1024);
    expect(uploadMaxFileBytes, 10000 * uploadChunkBytes);
  });

  test('lets a named file within the bound start, refuses the others', () {
    expect(uploadStartRefusal(name: 'clip.mp4', size: 10, maxFileBytes: 100), isNull);
    final large = uploadStartRefusal(name: 'clip.mp4', size: 101, maxFileBytes: 100);
    expect(large?.kind, 'tooLarge');
    expect(large?.field, 'size');
    final named = uploadStartRefusal(name: '../clip', size: 10, maxFileBytes: 100);
    expect(named?.kind, 'invalid');
    expect(named?.field, 'name');
  });

  test('appends, acknowledges and refuses the parts as the kit plans', () {
    final size = uploadChunkBytes + 5;
    final first = planUploadChunk(
      size: size,
      received: 0,
      offset: 0,
      length: uploadChunkBytes,
    );
    expect(first, isA<UploadAppend>().having((c) => c.part, 'part', 1));
    expect((first as UploadAppend).isLast, isFalse);
    final last = planUploadChunk(
      size: size,
      received: uploadChunkBytes,
      offset: uploadChunkBytes,
      length: 5,
    );
    expect(last, isA<UploadAppend>().having((c) => c.isLast, 'last', isTrue));
    expect(
      planUploadChunk(
        size: size,
        received: size,
        offset: 0,
        length: uploadChunkBytes,
      ),
      isA<UploadHeld>().having((c) => c.isLast, 'last', isFalse),
    );
    final gap = planUploadChunk(
      size: size,
      received: 0,
      offset: uploadChunkBytes,
      length: 5,
    );
    expect(
      gap,
      isA<UploadRefused>().having((c) => c.refusal.kind, 'kind', 'conflict'),
    );
  });

  test('reads the session of a token, and none of another text', () {
    final session = uploadSessionOf(
      '0123456789abcdefghijklmnopqrstuvwxyzABC-_Zz',
    );
    expect(session?.id, hasLength(64));
    expect(session?.stagingKey, '.uploads/${session?.id}');
    expect(uploadSessionOf('short'), isNull);
  });
}
