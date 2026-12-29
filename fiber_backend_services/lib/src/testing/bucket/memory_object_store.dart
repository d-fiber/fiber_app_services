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

import 'package:fiber_backend_services/src/bucket/object_store.dart';
import 'package:fiber_backend_services/src/bucket/visibility.dart';
import 'package:fiber_backend_services/src/types/values/clock.dart';

/// An [ObjectStore] held in memory, for the tests of a project.
///
/// Its addresses use the `memory` scheme and cannot be fetched; a signed
/// one carries its expiry, which [readSigned] honours. It keeps resumable
/// uploads too, so a test sends a file in parts to a route `Upload`
/// without a bucket; [openUploads] says how many are still open.
///
/// ```dart
/// await BucketCapability.initializeWith(MemoryObjectStore());
/// ```
final class MemoryObjectStore implements ResumableObjectStore {
  /// The bytes and the type of each object, by bucket and key.
  final Map<String, _Stored> _objects = {};

  /// The parts of each open resumable upload, by its handle, then by the
  /// number of the part.
  final Map<String, Map<int, Uint8List>> _uploads = {};

  /// The number the next resumable upload is named after.
  int _nextUpload = 0;

  /// How many resumable uploads are open: started, neither closed by their
  /// last part nor abandoned.
  int get openUploads => _uploads.length;

  /// The type the object at [key] in the bucket of [visibility] was
  /// written with, or null.
  String? contentTypeOf({required String key, required Visibility visibility}) =>
      _objects[_place(visibility: visibility, key: key)]?.contentType;

  /// The bytes a signed address of this store reads, or null once it has
  /// expired or when nothing is there.
  Uint8List? readSigned(Uri address) {
    final expires = DateTime.parse(address.queryParameters['expires']!);
    if (!Clock.now().isBefore(expires)) return null;
    return _objects[_place(visibility: Visibility.private, key: address.path.substring(1))]?.bytes;
  }

  Future<void> _write({
    required String key,
    required Uint8List bytes,
    required Visibility visibility,
    required String contentType,
    required bool isInline,
  }) async => _objects[_place(visibility: visibility, key: key)] = _Stored(
    bytes: Uint8List.fromList(bytes),
    contentType: contentType,
  );

  Future<Uint8List?> _read({required String key, required Visibility visibility}) async =>
      _objects[_place(visibility: visibility, key: key)]?.bytes;

  Future<void> _remove({required Iterable<String> keys, required Visibility visibility}) async {
    for (final key in keys) {
      _objects.remove(_place(visibility: visibility, key: key));
    }
  }

  @override
  Uri publicUrl(String key) => Uri(scheme: 'memory', host: 'public', path: '/$key');

  @override
  Future<Uri> signedUrl({required String key, required Duration validity}) async => Uri(
    scheme: 'memory',
    host: 'private',
    path: '/$key',
    queryParameters: {'expires': Clock.now().add(validity).toIso8601String()},
  );

  @override
  Future<String> openResumable(String key) async {
    final handle = '$key#${_nextUpload++}';
    _uploads[handle] = {};
    return handle;
  }

  /// Keeps [part] under its [number], then, once it ends the file, joins
  /// the parts in order into the private object at [key].
  ///
  /// Throws a [StateError] for an upload this store does not hold whose
  /// object does not hold [total] bytes, and for parts that do not follow
  /// each other from 1 or do not add up to [total], as S3 refuses them.
  @override
  Future<void> sendResumable({
    required String key,
    required String handle,
    required Uint8List part,
    required int number,
    required int offset,
    required int total,
  }) async {
    final parts = _uploads[handle];
    if (parts == null) {
      if (_objects[_place(visibility: Visibility.private, key: key)]?.bytes.length == total) return;
      throw StateError('This store no longer knows the upload $handle.');
    }
    parts[number] = Uint8List.fromList(part);
    if (offset + part.length < total) return;
    final whole = BytesBuilder(copy: false);
    for (var each = 1; each <= parts.length; each++) {
      whole.add(
        parts[each] ?? (throw StateError('The part $each is missing.')),
      );
    }
    if (whole.length != total) {
      throw StateError('The parts hold ${whole.length} bytes of $total.');
    }
    _uploads.remove(handle);
    _objects[_place(visibility: Visibility.private, key: key)] = _Stored(
      bytes: whole.takeBytes(),
      contentType: 'application/octet-stream',
    );
  }

  @override
  Future<void> abortResumable({required String key, required String handle}) async => _uploads.remove(handle);

  Future<Uint8List?> _readRange({
    required String key,
    required Visibility visibility,
    required int start,
    required int end,
  }) async {
    final bytes = _objects[_place(visibility: visibility, key: key)]?.bytes;
    if (bytes == null) return null;
    return Uint8List.sublistView(
      bytes,
      start.clamp(0, bytes.length),
      end.clamp(0, bytes.length),
    );
  }

  @override
  Future<void> dispose() async {}

  @override
  ObjectEntry key(String key, {required Visibility visibility}) => ObjectEntry(
    get: () => _read(key: key, visibility: visibility),
    save: (bytes, {required contentType, required isInline}) =>
        _write(key: key, bytes: bytes, visibility: visibility, contentType: contentType, isInline: isInline),
    getRange: (start, end) => _readRange(key: key, visibility: visibility, start: start, end: end),
  );

  @override
  ObjectEntries keys(Iterable<String> keys, {required Visibility visibility}) => ObjectEntries(
    () => _remove(keys: keys, visibility: visibility),
  );
}

/// The key of [key] of [visibility] in the objects of a [MemoryObjectStore].
String _place({required Visibility visibility, required String key}) => '${visibility.name}/$key';

/// The bytes of an object of a [MemoryObjectStore], and its media type.
final class _Stored {
  /// The bytes of the object.
  final Uint8List bytes;

  /// Its media type.
  final String contentType;

  /// The [bytes] of an object of [contentType].
  const _Stored({required this.bytes, required this.contentType});
}
