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
import 'dart:io';
import 'dart:typed_data';

import 'package:fiber_backend_services/src/bucket/object_store.dart';
import 'package:fiber_backend_services/src/bucket/visibility.dart';
import 'package:fiber_backend_services/src/types/values/identifier.dart';
import 'package:test/test.dart';

/// Registers the tests every [ObjectStore] must pass, against the store
/// [create] builds.
///
/// [isOverHttp] fetches public and signed addresses with an HTTP client, as a
/// browser would; [isAccessEnforced] also checks that a private object is not
/// served at a public address and that a signed address stops working once
/// expired, which an emulator may not enforce.
///
/// A store that implements [ResumableObjectStore] also closes an upload
/// with its last part, sent twice, reads it back by ranges, and abandons
/// an upload, twice; another store skips those two tests. [isPartRetaken]
/// also sends a part before the last twice, which the emulator of Cloud
/// Storage gets wrong: it appends the part again instead of reading its
/// range, where Cloud Storage itself drops the bytes it holds.
///
/// ```dart
/// objectStoreConformity(description: 'S3ObjectStore', create: () => S3ObjectStore(url), isOverHttp: true);
/// ```
void objectStoreConformity({
  required String description,
  required FutureOr<ObjectStore> Function() create,
  bool isOverHttp = false,
  bool isAccessEnforced = false,
  bool isPartRetaken = true,
}) => group('$description keeps the promises of ObjectStore:', () {
  late ObjectStore store;
  late String key;
  final bytes = Uint8List.fromList(List.generate(4096, (i) => i % 251));

  setUp(() async {
    store = await create();
    key = 'conformity/${Identifier.next()}/file';
  });
  tearDown(() async {
    await store.keys([key], visibility: Visibility.public).delete();
    await store.keys([key], visibility: Visibility.private).delete();
    await store.dispose();
  });

  Future<void> put({required Visibility visibility, Uint8List? content}) =>
      store.key(key, visibility: visibility).save(content ?? bytes, contentType: 'application/pdf', isInline: true);

  test('reads back byte for byte what it wrote', () async {
    await put(visibility: Visibility.private);
    expect(await store.key(key, visibility: Visibility.private).get(), bytes);
  });

  test(
    'answers null for a key never written',
    () async => expect(await store.key(key, visibility: Visibility.public).get(), isNull),
  );

  test('keeps the two buckets apart', () async {
    await put(visibility: Visibility.private);
    expect(await store.key(key, visibility: Visibility.public).get(), isNull);
  });

  test('replaces an object written again at the same key', () async {
    await put(visibility: Visibility.public);
    await put(visibility: Visibility.public, content: Uint8List.fromList([1, 2, 3]));
    expect(await store.key(key, visibility: Visibility.public).get(), [1, 2, 3]);
  });

  test('closes a resumable upload with its last part, sent again or '
      'not, and reads it back by ranges', () async {
    final resumable = store;
    if (resumable is! ResumableObjectStore) {
      markTestSkipped('$description keeps no resumable upload.');
      return;
    }
    const part = uploadPartBytes;
    final file = Uint8List.fromList(
      List.generate(part + 1000, (i) => i * 7 % 251),
    );
    final handle = await resumable.startResumable(key);
    for (var round = 0; round < (isPartRetaken ? 2 : 1); round++) {
      await resumable.sendResumable(
        key: key,
        handle: handle,
        part: file.sublist(0, part),
        number: 1,
        offset: 0,
        total: file.length,
      );
    }
    for (var round = 0; round < 2; round++) {
      await resumable.sendResumable(
        key: key,
        handle: handle,
        part: file.sublist(part),
        number: 2,
        offset: part,
        total: file.length,
      );
    }

    expect(await store.key(key, visibility: Visibility.private).get(), file);
    expect(
      await resumable.key(key, visibility: Visibility.private).get(start: part - 10, end: part + 10),
      file.sublist(part - 10, part + 10),
    );
    expect(
      await resumable.key(key, visibility: Visibility.private).get(start: part, end: part + 5000),
      file.sublist(part),
    );
    expect(
      await resumable.key('$key-absent', visibility: Visibility.private).get(start: 0, end: 10),
      isNull,
    );
  });

  test('abandons a resumable upload, and one it no longer knows', () async {
    final resumable = store;
    if (resumable is! ResumableObjectStore) {
      markTestSkipped('$description keeps no resumable upload.');
      return;
    }
    final handle = await resumable.startResumable(key);
    await resumable.sendResumable(
      key: key,
      handle: handle,
      part: Uint8List.fromList(List.filled(uploadPartBytes, 1)),
      number: 1,
      offset: 0,
      total: uploadPartBytes + 1,
    );
    await resumable.abortResumable(key: key, handle: handle);
    await resumable.abortResumable(key: key, handle: handle);

    expect(await store.key(key, visibility: Visibility.private).get(), isNull);
  });

  test('removes an object, and a key without one without failing', () async {
    await put(visibility: Visibility.public);
    await store.keys([key, '$key-absent'], visibility: Visibility.public).delete();
    expect(await store.key(key, visibility: Visibility.public).get(), isNull);
  });

  if (isOverHttp) {
    test('serves a public object without a token, with its type', () async {
      await put(visibility: Visibility.public);
      final fetched = await _fetch(store.publicUrl(key));
      expect(fetched.status, 200);
      expect(fetched.type, startsWith('application/pdf'));
      expect(fetched.body, bytes);
    });

    test('serves a private object at its signed address', () async {
      await put(visibility: Visibility.private);
      final fetched = await _fetch(
        await store.signedUrl(key: key, validity: const Duration(minutes: 5)),
      );
      expect(fetched.status, 200);
      expect(fetched.body, bytes);
    });
  }

  if (isOverHttp && isAccessEnforced) {
    test('does not serve a private object at a public address', () async {
      await put(visibility: Visibility.private);
      final publicAddress = store.publicUrl(key);
      final privateAddress = publicAddress.replace(
        path: publicAddress.path.replaceFirst('-public/', '-private/'),
      );
      final fetched = await _fetch(privateAddress);
      expect(fetched.status, isNot(200));
    });

    test('stops serving a signed address once it has expired', () async {
      await put(visibility: Visibility.private);
      final address = await store.signedUrl(key: key, validity: const Duration(seconds: 1));
      await Future<void>.delayed(const Duration(milliseconds: 2500));
      final fetched = await _fetch(address);
      expect(fetched.status, isNot(200));
    });
  }
});

/// The status, the media type and the body of a plain GET of [address],
/// as a browser would send it.
Future<_Fetched> _fetch(Uri address) async {
  final client = HttpClient();
  try {
    final response = await (await client.getUrl(address)).close();
    final body = <int>[];
    await response.forEach(body.addAll);
    return _Fetched(status: response.statusCode, type: response.headers.contentType?.mimeType, body: body);
  } finally {
    client.close(force: true);
  }
}

/// What a plain GET answered: its status, its media type and its body.
final class _Fetched {
  /// The status code.
  final int status;

  /// The media type, null when the answer names none.
  final String? type;

  /// The bytes of the body.
  final List<int> body;

  /// The answer of [status], of [type], holding [body].
  const _Fetched({required this.status, required this.type, required this.body});
}
