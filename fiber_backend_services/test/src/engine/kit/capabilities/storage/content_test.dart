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
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:fiber_backend_services/src/engine/kit.dart';
import 'package:test/test.dart';

final Uint8List _scanJpeg = base64.decode(
  '/9j/////4AAISkZJRgAB/+AAEEpGWFggdGh1bWJuYWls/+4ADkFkb2JlAGQAAAAAAf/hAC'
  'JFeGlmAABJSSoACAAAAAEAEgEDAAEAAAAIAAAAAAAAAP8B/9sAQwMDAwMDAwMDAwMDAwMD'
  'AwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMD/9'
  'oACAEBAAA/ABL/ADT/0Fb//9F4/8QABgABAgP//gAPYmV0d2VlbiBzY2Fuc//aAAgBAQAA'
  'PwCavP8A/9l0cmFpbGVy',
);

final Uint8List _cameraPng = base64.decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAF3RFWHRMb2NhdGlvbgA0OC'
  '44NTY2LDIuMzUyMh7HDlcAAAAJcEhZcwAACxMAAAsTAQCanBgAAABcZVhJZk1NACoAAAAI'
  'AAIBEgADAAAAAQAGAACIJQAEAAAAAQAAACYAAAAAAAIAAQACAAAAAk4AAAAAAgAFAAAAAw'
  'AAAEQAAAAAAAAAMAAAAAEAAAAzAAAAAQAAABgAAAABbqEDQQAAAANpQ0NQAQIDdC3avgAA'
  'AAd0SU1FB+oKCwwAAO+g9IAAAAAMcHJWdHByaXZhdGUgbm90ZWerOpMAAAAQUFJWVGNyaX'
  'RpY2FsIHVua25vd26ETp9UAAAAEUlEQVR4nGP4z8DA8B+MgBgAHfAD/dPQfSYAAAAASUVO'
  'RK5CYIJhZnRlciB0aGUgZW5k',
);

final Uint8List _cameraWebp = base64.decode(
  'UklGRkABAABXRUJQVlA4WAoAAAAsAAAAAQAAAQAASUNDUAMAAAABAgMAVlA4TBEAAAAvAU'
  'AAAA+w//Mf8x8VMqL/AQBFWElGXAAAAE1NACoAAAAIAAIBEgADAAAAAQABAACIJQAEAAAA'
  'AQAAACYAAAAAAAIAAQACAAAAAk4AAAAAAgAFAAAAAwAAAEQAAAAAAAAAMAAAAAEAAAAzAA'
  'AAAQAAABgAAAABRVhJRmIAAABFeGlmAABNTQAqAAAACAACARIAAwAAAAEACAAAiCUABAAA'
  'AAEAAAAmAAAAAAACAAEAAgAAAAJOAAAAAAIABQAAAAMAAABEAAAAAAAAADAAAAABAAAAMw'
  'AAAAEAAAAYAAAAAVhNUCAcAAAAPHg6eG1wbWV0YT5QYXJpczwveDp4bXBtZXRhPkFMUEgB'
  'AAAACQBWUDhYAAAAAHRyYWlsaW5n',
);

final Uint8List _locatedHeic = base64.decode(
  'AAAAGGZ0eXBoZWljAAAAAG1pZjFoZWljAAAAkW1ldGEAAAAAAAAAIWhkbHIAAAAAAAAAAH'
  'BpY3QAAAAAAAAAAAAAAAAAAAAAOGlpbmYAAAAAAAIAAAAVaW5mZQIAAAAAAQAAaHZjMQAA'
  'AAAVaW5mZQIAAAAAAgAARXhpZgAAAAAsaWxvYwAAAABEAAACAAEAAAABAAAAsQAAAAgAAg'
  'AAAAEAAAC5AAAAZgAAAHZtZGF0cGl4ZWxzISEAAAAGRXhpZgAATU0AKgAAAAgAAgESAAMA'
  'AAABAAYAAIglAAQAAAABAAAAJgAAAAAAAgABAAIAAAACTgAAAAACAAUAAAADAAAARAAAAA'
  'AAAAAwAAAAAQAAADMAAAABAAAAGAAAAAE=',
);

final Uint8List _unlocatedHeic = base64.decode(
  'AAAAGGZ0eXBoZWljAAAAAG1pZjFoZWljAAAAg21ldGEAAAAAAAAAIWhkbHIAAAAAAAAAAH'
  'BpY3QAAAAAAAAAAAAAAAAAAAAAOGlpbmYAAAAAAAIAAAAVaW5mZQIAAAAAAQAAaHZjMQAA'
  'AAAVaW5mZQIAAAAAAgAARXhpZgAAAAAeaWxvYwAAAABEAAABAAEAAAABAAAAowAAAAgAAA'
  'B2bWRhdHBpeGVscyEhAAAABkV4aWYAAE1NACoAAAAIAAIBEgADAAAAAQAGAACIJQAEAAAA'
  'AQAAACYAAAAAAAIAAQACAAAAAk4AAAAAAgAFAAAAAwAAAEQAAAAAAAAAMAAAAAEAAAAzAA'
  'AAAQAAABgAAAAB',
);

String _digestOf(StrippedFile stripped) => switch (stripped) {
  CleanedFile(:final bytes) => sha256.convert(bytes).toString(),
  UnchangedFile() => 'unchanged',
  RefusedFile() => 'refused',
};

/// An image of [kind] and the digest of its bytes once stripped.
final class _Stripped {
  final String kind;
  final Uint8List file;
  final String digest;

  _Stripped({required this.kind, required this.file, required this.digest});
}

void main() {
  test('strips each image to the bytes scribe wrote in pure Dart', () {
    final expected = [
      _Stripped(
        kind: 'jpeg',
        file: _scanJpeg,
        digest: '3e7ab14d10498de048658d24d8e22d0f52da58cfd52fb649ffae3216b886c3e2',
      ),
      _Stripped(
        kind: 'png',
        file: _cameraPng,
        digest: '9cb9361f6dcccff8eeac845265bcb2e24d3249d1c97886f201c5657c0c140754',
      ),
      _Stripped(
        kind: 'webp',
        file: _cameraWebp,
        digest: '3a8826c67aaf12a64a95e048142a314ca1f66fbd95659699bb4ba84a97755db4',
      ),
      _Stripped(
        kind: 'heic',
        file: _locatedHeic,
        digest: '9b5b8763ebcb8a07e3ffbd491bca82f5b25c6e3f3dcfca0edbca2f0ed981d66b',
      ),
      _Stripped(kind: 'heic', file: _unlocatedHeic, digest: 'refused'),
    ];
    for (final stripped in expected) {
      expect(_digestOf(stripFileMetadata(stripped.kind, stripped.file)), stripped.digest, reason: stripped.kind);
    }
  });

  test('keeps a kind without metadata as it came', () {
    final pdf = Uint8List.fromList(ascii.encode('%PDF-1.7 GPS'));
    expect(stripFileMetadata('pdf', pdf), isA<UnchangedFile>());
  });

  test('checks the signature on the first bytes of a large part', () {
    final part = Uint8List(8 << 20)..setAll(0, [0xFF, 0xD8, 0xFF]);
    expect(fileMatches(kind: 'jpeg', bytes: part), isTrue);
    expect(fileMatches(kind: 'png', bytes: part), isFalse);
    expect(
      fileMatches(kind: 'text', bytes: part),
      isFalse,
      reason: 'NUL bytes',
    );
    expect(
      fileMatches(kind: 'text', bytes: Uint8List.fromList(utf8.encode('héllo'))),
      isTrue,
    );
    expect(fileMatches(kind: 'binary', bytes: Uint8List(0)), isTrue);
  });

  test('checks a blurhash', () {
    expect(isValidBlurHash('LEHV6nWB2yk8pyo0adR*.7kCMdnj'), isTrue);
    expect(isValidBlurHash('LEHV6nWB2yk8pyo0adR*.7kCMdn'), isFalse);
    expect(isValidBlurHash('é0000j'), isFalse);
  });

  test(
    'refuses a kind the kit does not name',
    () => expect(
      () => fileMatches(kind: 'svg', bytes: Uint8List(4)),
      throwsA(
        isA<KitFailure>().having((f) => f.kind, 'kind', KitFailureKind.invalid),
      ),
    ),
  );

  test('streams an MP3 in chunks without its tags', () {
    final tagged = Uint8List.fromList([
      ...ascii.encode('ID3'),
      4,
      0,
      0,
      0,
      0,
      0,
      2,
      ...ascii.encode('hi'),
      0xFF,
      0xFB,
      1,
      2,
    ]);
    final stream = MetadataStream(limit: 1024);
    final out = <int>[];
    for (var at = 0; at < tagged.length; at += 3) {
      final end = at + 3 < tagged.length ? at + 3 : tagged.length;
      final part = stream.feed(Uint8List.sublistView(tagged, at, end));
      out.addAll((part as CleanedPart).bytes);
    }
    out.addAll((stream.finish() as CleanedPart).bytes);
    expect(out, [0xFF, 0xFB, 1, 2], reason: 'the leading tag is dropped');
  });

  test('refuses a stream past its limit, then every call', () {
    final stream = MetadataStream(limit: 4);
    final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, ...List.filled(20, 0)]);
    final part = stream.feed(jpeg);
    expect(
      part,
      isA<RefusedPart>().having(
        (p) => p.refusal,
        'refusal',
        MetadataRefusal.tooLarge,
      ),
    );
    expect(stream.feed([1]), isA<RefusedPart>());
    stream.close();
    expect(() => stream.feed([1]), throwsStateError);
  });

  test(
    'recognizes the kinds added for documents, sound, video and raw photos',
    () {
      final zip = Uint8List.fromList([
        0x50,
        0x4B,
        0x03,
        0x04,
        ...List.filled(8, 0),
      ]);
      for (final kind in ['docx', 'xlsx', 'pptx', 'odt', 'ods', 'odp']) {
        expect(
          fileMatches(kind: kind, bytes: zip),
          isTrue,
          reason: kind,
        );
      }
      expect(fileMatches(kind: 'flac', bytes: ascii.encode('fLaC\x00\x00\x00\x00')), isTrue);
      expect(
        fileMatches(kind: 'mkv', bytes: Uint8List.fromList([0x1A, 0x45, 0xDF, 0xA3])),
        isTrue,
      );
      expect(
        fileMatches(kind: 'avi', bytes: ascii.encode('RIFF\x00\x00\x00\x00AVI ')),
        isTrue,
      );
      expect(fileMatches(kind: 'raw', bytes: ascii.encode('IIRO\x08\x00\x00\x00')), isTrue);
      expect(
        fileMatches(kind: 'avi', bytes: ascii.encode('RIFF\x00\x00\x00\x00WAVE')),
        isFalse,
      );
    },
  );
}
