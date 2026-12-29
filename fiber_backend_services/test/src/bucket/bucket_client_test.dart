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

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:fiber_backend_services/fiber_backend_services.dart';
import 'package:fiber_backend_services/src/bucket/object_store.dart';
import 'package:fiber_backend_services/testing.dart';

import '../support/clients.dart';
import 'support/images.dart';
import 'support/part_uploads.dart';

final Uint8List _png = plainPng;
final Uint8List _pdf = Uint8List.fromList(ascii.encode('%PDF-1.7 body'));
const String _blurHash = 'LEHV6nWB2yk8pyo0adR*.7kCMdnj';

final class _Parts implements PartUpload {
  final _CheckedStore store;
  final String key;
  final Visibility visibility;
  final String contentType;
  final BytesBuilder sent = BytesBuilder();

  _Parts({required this.store, required this.key, required this.visibility, required this.contentType});

  @override
  Future<void> send({required Uint8List part, required String sha256}) async {
    expect(sha256, crypto.sha256.convert(part).toString());
    store.parts.add(part.length);
    sent.add(part);
  }

  @override
  Future<void> complete(Uint8List part, {required String sha256}) async {
    await send(part: part, sha256: sha256);
    store.completed++;
    await store.memory
        .key(key, visibility: visibility)
        .save(sent.takeBytes(), contentType: contentType, isInline: true);
  }

  @override
  Future<void> abort() async => store.aborted++;
}

final class _CheckedStore implements CheckedObjectStore {
  final MemoryObjectStore memory = MemoryObjectStore();
  final List<int> limits = [];
  final List<String> hashes = [];
  final List<int> parts = [];
  int opened = 0;
  int completed = 0;
  int aborted = 0;

  @override
  Future<ObjectListing> listAfter(
    Visibility visibility,
    String after,
    int limit,
  ) => throw UnimplementedError('no listing in a declaration test');

  @override
  Future<PartUpload> openUpload(
    String key, {
    required Visibility visibility,
    required String contentType,
    required bool isInline,
  }) async {
    opened++;
    return _Parts(store: this, key: key, visibility: visibility, contentType: contentType);
  }

  @override
  Future<void> putHashed(
    String key,
    Uint8List bytes, {
    required String sha256,
    required Visibility visibility,
    required String contentType,
    required bool isInline,
  }) {
    hashes.add(sha256);
    return memory.key(key, visibility: visibility).save(bytes, contentType: contentType, isInline: isInline);
  }

  Future<Uint8List?> _readAtMost({required String key, required Visibility visibility, required int maxBytes}) async {
    limits.add(maxBytes);
    return memory.key(key, visibility: visibility).get();
  }

  Future<Uint8List?> _read({required String key, required Visibility visibility}) =>
      memory.key(key, visibility: visibility).get();

  Future<void> _write({
    required String key,
    required Uint8List bytes,
    required Visibility visibility,
    required String contentType,
    required bool isInline,
  }) => throw StateError('a leaf wrote without the hash it computed');

  Future<void> _remove({required Iterable<String> keys, required Visibility visibility}) =>
      memory.keys(keys, visibility: visibility).delete();

  @override
  Uri publicUrl(String key) => memory.publicUrl(key);

  @override
  Future<Uri> signedUrl({required String key, required Duration validity}) =>
      memory.signedUrl(key: key, validity: validity);

  @override
  Future<void> dispose() => memory.dispose();

  @override
  ObjectEntry key(String key, {required Visibility visibility}) => ObjectEntry(
    get: () => _read(key: key, visibility: visibility),
    save: (bytes, {required contentType, required isInline}) =>
        _write(key: key, bytes: bytes, visibility: visibility, contentType: contentType, isInline: isInline),
    getAtMost: (maxBytes) => _readAtMost(key: key, visibility: visibility, maxBytes: maxBytes),
  );

  @override
  ObjectEntries keys(Iterable<String> keys, {required Visibility visibility}) =>
      ObjectEntries(() => _remove(keys: keys, visibility: visibility));
}

BucketClientBuilder _avatars(String template) => BucketClientBuilder('avatars')
  ..public(template)
  ..accept(
    const [FileType.png, FileType.jpeg],
    maxSize: const Size.kilobytes(1),
  );

BucketClientBuilder _videos() => BucketClientBuilder('videos')
  ..private('videos/{id}')
  ..accept(const [FileType.mp4], maxSize: const Size.megabytes(20));

Uint8List _mp4(int length) {
  final ftyp = _box(
    type: ascii.encode('ftyp'),
    body: [
      ...ascii.encode('isom'),
      0,
      0,
      2,
      0,
    ],
  );
  final mdat = _box(
    type: ascii.encode('mdat'),
    body: patterned(length: length - ftyp.length - 8),
  );
  return Uint8List.fromList([...ftyp, ...mdat]);
}

Uint8List _box({required List<int> type, required List<int> body}) {
  final size = 8 + body.length;
  return Uint8List.fromList([
    size >> 24 & 0xFF,
    size >> 16 & 0xFF,
    size >> 8 & 0xFF,
    size & 0xFF,
    ...type,
    ...body,
  ]);
}

List<int> _be32(int value) => [
  value >> 24 & 0xFF,
  value >> 16 & 0xFF,
  value >> 8 & 0xFF,
  value & 0xFF,
];

Uint8List _fullBox({required String type, required List<int> body}) =>
    _box(type: ascii.encode(type), body: [0, 0, 0, 0, ...body]);

Uint8List _actionCamera(List<int> place) {
  final ftyp = _box(type: ascii.encode('ftyp'), body: ascii.encode('mp41\x00\x00\x00\x00'));
  final frames = ascii.encode('frames of the video');
  final mdat = _box(type: ascii.encode('mdat'), body: [...frames, ...place, ...frames]);
  final sampleAt = ftyp.length + 8 + frames.length;
  final stbl = _box(
    type: ascii.encode('stbl'),
    body: [
      ..._fullBox(
        type: 'stsd',
        body: [
          ..._be32(1),
          ..._box(type: ascii.encode('gpmd'), body: List.filled(8, 0)),
        ],
      ),
      ..._fullBox(type: 'stsz', body: [..._be32(0), ..._be32(1), ..._be32(place.length)]),
      ..._fullBox(type: 'stsc', body: [..._be32(1), ..._be32(1), ..._be32(1), ..._be32(1)]),
      ..._fullBox(type: 'stco', body: [..._be32(1), ..._be32(sampleAt)]),
    ],
  );
  final hdlr = _fullBox(
    type: 'hdlr',
    body: [
      0,
      0,
      0,
      0,
      ...ascii.encode('meta'),
      ...List.filled(12, 0),
    ],
  );
  final trak = _box(
    type: ascii.encode('trak'),
    body: _box(
      type: ascii.encode('mdia'),
      body: [
        ...hdlr,
        ..._box(type: ascii.encode('minf'), body: stbl),
      ],
    ),
  );
  return Uint8List.fromList([
    ...ftyp,
    ...mdat,
    ..._box(type: ascii.encode('moov'), body: trak),
  ]);
}

bool _contains({required List<int> haystack, required List<int> needle}) {
  for (var at = 0; at + needle.length <= haystack.length; at++) {
    var isFound = true;
    for (var index = 0; index < needle.length && isFound; index++) {
      isFound = haystack[at + index] == needle[index];
    }
    if (isFound) return true;
  }
  return false;
}

Stream<List<int>> _chunked(Uint8List bytes) async* {
  const chunk = 64 * 1024;
  for (var start = 0; start < bytes.length; start += chunk) {
    yield Uint8List.sublistView(
      bytes,
      start,
      start + chunk > bytes.length ? bytes.length : start + chunk,
    );
  }
}

BucketClientBuilder _contracts(String template) => BucketClientBuilder('contracts')
  ..private(template)
  ..accept(const [FileType.pdf], maxSize: const Size.megabytes(1));

void main() {
  late MemoryObjectStore store;

  setUp(() async {
    await TestDatabase.initialize();
    store = MemoryObjectStore();
    await BucketCapability.initializeWith(
      store: store,
      publicBase: Uri.parse('https://files.example.com'),
    );
    await Postgres.migrate();
  });
  tearDown(() async {
    await BucketCapability.reset();
    await TestDatabase.dispose();
    Migrations.reset();
  });

  test(
    'stores an upload in the bucket and the index, with a versioned address',
    () async {
      final avatars = _avatars('users/{userId}/avatar');
      final result = await avatars.upload(
        _png,
        ['42'],
        filename: 'me.png',
        blurHash: _blurHash,
      );
      final object = (result as Stored).object;
      expect(object.key, 'users/42/avatar');
      expect(object.contentType, 'image/png');
      expect(object.byteSize, _png.length);
      expect(object.blurHash, _blurHash);
      expect(
        object.url.toString(),
        'https://files.example.com/users/42/avatar?v=${object.checksum.substring(0, 12)}',
      );
      expect(await store.key('users/42/avatar', visibility: Visibility.public).get(), _png);
      expect((await avatars.key(['42']).get())?.checksum, object.checksum);
    },
  );

  test(
    'refuses before writing anything what its declaration does not allow',
    () async {
      final avatars = _avatars('users/{userId}/avatar');
      expect(
        await avatars.upload(Uint8List(2048), ['42'], filename: 'big.png'),
        isA<TooLarge>(),
      );
      expect(
        await avatars.upload(_pdf, ['42'], filename: 'scan.pdf'),
        isA<UploadRejected>(),
      );
      expect(
        await avatars.upload(_pdf, ['42'], filename: 'fake.png'),
        isA<UploadRejected>(),
      );
      expect(
        await avatars.upload(
          _png,
          ['42'],
          filename: 'me.png',
          blurHash: 'nope',
        ),
        isA<UploadRejected>(),
      );
      expect(await avatars.key(['42']).get(), isNull);
      expect(await store.key('users/42/avatar', visibility: Visibility.public).get(), isNull);
    },
  );

  test('hands a cloud store the hash it computed and the size it '
      'declared', () async {
    await BucketCapability.reset();
    Migrations.reset();
    final checked = _CheckedStore();
    await BucketCapability.initializeWith(
      store: checked,
      publicBase: Uri.parse('https://files.example.com'),
    );
    final avatars = _avatars('users/{userId}/avatar');
    final result = await avatars.upload(_png, ['42'], filename: 'me.png');

    expect(checked.hashes, [(result as Stored).object.checksum]);
    expect(await avatars.read(['42']), _png);
    expect(checked.limits, [1024]);
  });

  test('keeps a photo without the place it was taken, unless the '
      'declaration keeps its metadata', () async {
    final photo = Uint8List.fromList([
      0xFF,
      0xD8,
      ...jpegBlock(marker: 0xE1, payload: [...ascii.encode('Exif'), 0, 0, ...cameraTiff()]),
      ...jpegFrame,
    ]);
    final avatars = BucketClientBuilder('avatars')
      ..public('users/{userId}/avatar')
      ..accept(const [FileType.jpeg], maxSize: const Size.kilobytes(4));
    final originals = BucketClientBuilder('originals')
      ..private('originals/{userId}')
      ..accept(const [FileType.jpeg], maxSize: const Size.kilobytes(4))
      ..keepMetadata();

    final cleaned = await avatars.upload(photo, ['42'], filename: 'me.jpg');
    final kept = await originals.upload(photo, ['42'], filename: 'me.jpg');

    final stored = (await store.key('users/42/avatar', visibility: Visibility.public).get())!;
    expect(stored.length, lessThan(photo.length));
    expect(stored.length, (cleaned as Stored).object.byteSize);
    expect(stored.sublist(stored.length - jpegFrame.length), jpegFrame);
    expect(
      String.fromCharCodes(stored),
      isNot(contains(String.fromCharCodes(gpsLatitude))),
    );
    expect(await store.key('originals/42', visibility: Visibility.private).get(), photo);
    expect((kept as Stored).object.byteSize, photo.length);
  });

  test('refuses a second keepMetadata, and one once in use', () async {
    final originals = BucketClientBuilder('originals')
      ..private('originals/{userId}')
      ..accept(const [FileType.jpeg], maxSize: const Size.kilobytes(4))
      ..keepMetadata();
    expect(originals.isMetadataKept, isTrue);
    expect(originals.keepMetadata, throwsA(isA<DuplicateDeclarationError>()));
    final avatars = _avatars('users/{userId}/avatar');
    await avatars.key(['1']).get();
    expect(avatars.keepMetadata, throwsStateError);
  });

  test('refuses a preview on a file that is not an image', () async {
    final contracts = _contracts('contracts/{id}/signed');
    expect(
      await contracts.upload(
        _pdf,
        ['c1'],
        filename: 'c.pdf',
        blurHash: _blurHash,
      ),
      isA<UploadRejected>(),
    );
  });

  test('removes the former object when an upload changes bucket', () async {
    final public = _avatars('people/{id}/avatar');
    await public.upload(_png, ['1'], filename: 'a.png');
    final moving = BucketClientBuilder('moved')
      ..private('people/{id}/avatar')
      ..accept(const [FileType.png], maxSize: const Size.kilobytes(1));
    await moving.upload(_png, ['1'], filename: 'a.png');
    expect(await store.key('people/1/avatar', visibility: Visibility.public).get(), isNull);
    expect(await store.key('people/1/avatar', visibility: Visibility.private).get(), _png);
  });

  test(
    'lists a folder without reaching a sibling whose name only looks alike',
    () async {
      final avatars = _avatars('users/{userId}/avatar');
      await avatars.upload(_png, ['user_1'], filename: 'a.png');
      await avatars.upload(_png, ['userX1'], filename: 'a.png');
      await avatars.upload(_png, ['user_12'], filename: 'a.png');
      final page = await avatars.list(
        arguments: const [],
        request: PageRequest(offset: 0, size: 10),
      );
      expect(page.items, hasLength(3));
      final contracts = _contracts('contracts/{userId}/{documentId}');
      await contracts.upload(_pdf, ['user_1', 'd1'], filename: 'c.pdf');
      await contracts.upload(_pdf, ['user_12', 'd1'], filename: 'c.pdf');
      final mine = await contracts.list(
        arguments: [
          'user_1',
        ],
        request: PageRequest(offset: 0, size: 10),
      );
      expect(mine.items.map((o) => o.key).toList(), ['contracts/user_1/d1']);
      expect(mine.items.single.url, isNull);
    },
  );

  test('removes a folder, the bytes and the index rows', () async {
    final contracts = _contracts('contracts/{userId}/{documentId}');
    await contracts.upload(_pdf, ['7', 'd1'], filename: 'c.pdf');
    await contracts.upload(_pdf, ['7', 'd2'], filename: 'c.pdf');
    await contracts.upload(_pdf, ['8', 'd1'], filename: 'c.pdf');
    expect(await contracts.keys(['7']).delete(), 2);
    expect(await store.key('contracts/7/d1', visibility: Visibility.private).get(), isNull);
    expect(await contracts.key(['7', 'd2']).get(), isNull);
    expect(await contracts.key(['8', 'd1']).get(), isNotNull);
  });

  test('refuses a folder of as many arguments as a file', () async {
    final contracts = _contracts('contracts/{userId}/{documentId}');
    expect(
      () => contracts.list(arguments: ['7', 'd1'], request: PageRequest(offset: 0, size: 10)),
      throwsArgumentError,
    );
  });

  test('removes one file, the bytes and the index row', () async {
    final avatars = _avatars('users/{userId}/avatar');
    await avatars.upload(_png, ['9'], filename: 'a.png');
    await avatars.remove(['9']);
    expect(await avatars.key(['9']).get(), isNull);
    expect(await store.key('users/9/avatar', visibility: Visibility.public).get(), isNull);
  });

  test('hands out a signed address for a private file only', () async {
    final contracts = _contracts('contracts/{id}/signed');
    await contracts.upload(_pdf, ['c2'], filename: 'c.pdf');
    final address = await contracts.signedUrl([
      'c2',
    ], const Duration(minutes: 1));
    expect(store.readSigned(address), _pdf);
    expect(() => contracts.url(['c2']), throwsStateError);
    expect((await contracts.key(['c2']).get())?.url, isNull);
    final avatars = _avatars('users/{userId}/avatar');
    expect(
      () => avatars.signedUrl(['1'], const Duration(minutes: 1)),
      throwsStateError,
    );
  });

  test('refuses two declarations whose keys could meet', () {
    _avatars('users/{userId}/avatar');
    expect(() => _avatars('users/{other}/cover'), throwsArgumentError);
    expect(() => _avatars('users/{userId}/avatar'), returnsNormally);
  });

  test('refuses a setting given twice, or once it served a call', () {
    final avatars = _avatars('users/{userId}/avatar');
    expect(
      () => avatars.public('users/{userId}/avatar'),
      throwsA(isA<DuplicateDeclarationError>()),
    );
    expect(
      () => BucketClientBuilder(
        'none',
      ).accept(const [], maxSize: const Size.bytes(1)),
      throwsArgumentError,
    );
    avatars.url(['1']);
    expect(
      () => avatars.accept(const [FileType.png], maxSize: const Size.bytes(1)),
      throwsStateError,
    );
  });

  test('refuses a call before its template and its types', () {
    expect(() => BucketClientBuilder('bare').url(['1']), throwsStateError);
    final untyped = BucketClientBuilder('untyped')..public('untyped/{id}');
    expect(
      () => untyped.upload(_png, ['1'], filename: 'a.png'),
      throwsStateError,
    );
  });

  group('uploadStream', () {
    late _CheckedStore checked;

    setUp(() async {
      await BucketCapability.reset();
      Migrations.reset();
      checked = _CheckedStore();
      await BucketCapability.initializeWith(store: checked);
    });

    test('writes a stream larger than a part in parts, hashed whole', () async {
      final video = _mp4(2 * uploadPartBytes + 1234);

      final result = await _videos().uploadStream(
        body: _chunked(video),
        arguments: ['v1'],
        filename: 'holiday.mp4',
        length: video.length,
      );

      final object = (result as Stored).object;
      expect(checked.parts, [uploadPartBytes, uploadPartBytes, 1234]);
      expect(object.checksum, crypto.sha256.convert(video).toString());
      expect(object.byteSize, video.length);
      expect(await checked.memory.key('videos/v1', visibility: Visibility.private).get(), video);
      expect([checked.opened, checked.completed, checked.aborted], [1, 1, 0]);
    });

    test('completes with the part held back when the stream ends on a '
        'part boundary', () async {
      final video = _mp4(2 * uploadPartBytes);

      final result = await _videos().uploadStream(
        body: _chunked(video),
        arguments: ['v2'],
        filename: 'holiday.mp4',
      );

      expect(result, isA<Stored>());
      expect(checked.parts, [uploadPartBytes, uploadPartBytes]);
      expect(await checked.memory.key('videos/v2', visibility: Visibility.private).get(), video);
    });

    test('writes a stream no larger than a part in one call', () async {
      final video = _mp4(1000);

      final result = await _videos().uploadStream(
        body: _chunked(video),
        arguments: ['v3'],
        filename: 'clip.mp4',
      );

      expect((result as Stored).object.byteSize, 1000);
      expect(checked.opened, 0);
      expect(checked.hashes, [crypto.sha256.convert(video).toString()]);
    });

    test('abandons the parts sent once the stream passes the size', () async {
      final video = _mp4(3 * uploadPartBytes);

      final result = await _videos().uploadStream(
        body: _chunked(video),
        arguments: ['v4'],
        filename: 'long.mp4',
      );

      expect(result, isA<TooLarge>());
      expect(checked.aborted, 1);
      expect(checked.completed, 0);
      expect(await _videos().key(['v4']).get(), isNull);
    });

    test('refuses an announced size over the limit before reading', () async {
      final result = await _videos().uploadStream(
        body: Stream.error(StateError('the body was read')),
        arguments: ['v5'],
        filename: 'long.mp4',
        length: 21 * 1024 * 1024,
      );

      expect(result, isA<TooLarge>());
    });

    test(
      'refuses a first part of another type before opening an upload',
      () async {
        final notVideo = patterned(length: uploadPartBytes + 10);

        final result = await _videos().uploadStream(
          body: _chunked(notVideo),
          arguments: ['v6'],
          filename: 'fake.mp4',
        );

        expect(result, isA<UploadRejected>());
        expect(checked.opened, 0);
      },
    );

    test('refuses a stream shorter than announced and abandons it', () async {
      final video = _mp4(2 * uploadPartBytes + 1234);

      final result = await _videos().uploadStream(
        body: _chunked(video),
        arguments: ['v7'],
        filename: 'cut.mp4',
        length: video.length + 1,
      );

      expect(result, isA<UploadRejected>());
      expect([checked.opened, checked.completed, checked.aborted], [1, 0, 1]);
      expect(await checked.memory.key('videos/v7', visibility: Visibility.private).get(), isNull);
    });

    test('abandons the parts sent when the stream fails', () async {
      final video = _mp4(2 * uploadPartBytes + 10);
      Stream<List<int>> failing() async* {
        yield* _chunked(video);
        throw const FormatException('the connection was cut');
      }

      await expectLater(
        _videos().uploadStream(body: failing(), arguments: ['v8'], filename: 'cut.mp4'),
        throwsFormatException,
      );
      expect(checked.aborted, 1);
      expect(await _videos().key(['v8']).get(), isNull);
    });

    test('removes the place of a video as it streams, its samples '
        'untouched', () async {
      final place = ascii.encode('+48.8566+002.3522/');
      final location = _box(
        type: [0xA9, ...ascii.encode('xyz')],
        body: [0, 18, 0, 0, ...place],
      );
      final moov = _box(
        type: ascii.encode('moov'),
        body: _box(type: ascii.encode('udta'), body: location),
      );
      final head = _mp4(2 * uploadPartBytes + 100);
      final video = Uint8List.fromList([...head, ...moov]);

      final result = await _videos().uploadStream(
        body: _chunked(video),
        arguments: ['v10'],
        filename: 'holiday.mp4',
        length: video.length,
      );

      final object = (result as Stored).object;
      final stored = (await checked.memory.key('videos/v10', visibility: Visibility.private).get())!;
      expect(stored.length, video.length, reason: 'cleaned in place');
      expect(
        _contains(haystack: stored, needle: place),
        isFalse,
        reason: 'the place is gone',
      );
      expect(stored.sublist(0, head.length), head, reason: 'samples untouched');
      expect(object.checksum, crypto.sha256.convert(stored).toString());
      expect(object.byteSize, stored.length);
      expect(checked.parts.length, 3);
    });

    test('cleans the GPS track of an action camera whole, and refuses it '
        'streamed once its samples have passed', () async {
      final place = ascii.encode('+48.8566+002.3522/');
      final video = _actionCamera(place);

      final whole = await _videos().upload(video, [
        'g1',
      ], filename: 'gopro.mp4');
      final stored = (await checked.memory.key('videos/g1', visibility: Visibility.private).get())!;
      expect(whole, isA<Stored>());
      expect(
        _contains(haystack: stored, needle: place),
        isFalse,
        reason: 'the GPS sample is zeroed',
      );

      final streamed = await _videos().uploadStream(
        body: _chunked(video),
        arguments: ['g2'],
        filename: 'gopro.mp4',
      );
      expect(
        streamed,
        isA<UploadRejected>().having(
          (rejected) => rejected.reason,
          'reason',
          contains('metadata'),
        ),
      );
      expect(await _videos().key(['g2']).get(), isNull);
    });

    test(
      'keeps the place of a video whose declaration keeps metadata',
      () async {
        final place = ascii.encode('+48.8566+002.3522/');
        final moov = _box(
          type: ascii.encode('moov'),
          body: _box(type: ascii.encode('udta'), body: place),
        );
        final video = Uint8List.fromList([..._mp4(1000), ...moov]);
        final originals = BucketClientBuilder('originals')
          ..private('originals/{id}')
          ..accept(const [FileType.mp4], maxSize: const Size.megabytes(1))
          ..keepMetadata();

        final result = await originals.uploadStream(
          body: _chunked(video),
          arguments: ['o1'],
          filename: 'raw.mp4',
        );

        expect(result, isA<Stored>());
        expect(
          await checked.memory.key('originals/o1', visibility: Visibility.private).get(),
          video,
        );
      },
    );

    test('reads an image whole and keeps it without its metadata', () async {
      final photo = Uint8List.fromList([
        0xFF,
        0xD8,
        ...jpegBlock(marker: 0xE1, payload: [...ascii.encode('Exif'), 0, 0, ...cameraTiff()]),
        ...jpegFrame,
      ]);
      final photos = BucketClientBuilder('photos')
        ..public('photos/{id}')
        ..accept(const [FileType.jpeg], maxSize: const Size.kilobytes(4));

      final result = await photos.uploadStream(
        body: Stream.value(photo),
        arguments: ['p1'],
        filename: 'me.jpg',
      );

      expect((result as Stored).object.byteSize, lessThan(photo.length));
      expect(checked.opened, 0);
      final stored = (await checked.memory.key('photos/p1', visibility: Visibility.public).get())!;
      expect(stored.sublist(stored.length - jpegFrame.length), jpegFrame);
    });

    test('reads a file whole on a store that cannot write in parts', () async {
      await BucketCapability.reset();
      Migrations.reset();
      final memory = MemoryObjectStore();
      await BucketCapability.initializeWith(store: memory);
      final video = _mp4(uploadPartBytes + 10);

      final result = await _videos().uploadStream(
        body: _chunked(video),
        arguments: ['v9'],
        filename: 'clip.mp4',
      );

      expect(result, isA<Stored>());
      expect(await memory.key('videos/v9', visibility: Visibility.private).get(), video);
    });
  });
}
