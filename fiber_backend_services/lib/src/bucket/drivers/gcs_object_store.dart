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

import 'package:fiber_backend_services/src/bucket/bucket_url.dart';
import 'package:fiber_backend_services/src/bucket/drivers/service_part_upload.dart';
import 'package:fiber_backend_services/src/bucket/drivers/service_resumable.dart';
import 'package:fiber_backend_services/src/bucket/object_store.dart';
import 'package:fiber_backend_services/src/bucket/visibility.dart';
import 'package:fiber_backend_services/src/clients/cloud/google/google_api.dart';
import 'package:fiber_backend_services/src/clients/cloud/google/google_service_account.dart';
import 'package:fiber_backend_services/src/clients/cloud/http/cloud_client.dart';
import 'package:fiber_backend_services/src/engine/services.dart' show GoogleSignedApi, ObjectStoreHandle;
import 'package:fiber_backend_services/src/types/values/clock.dart';

/// An [ObjectStore] on Google Cloud Storage, through its JSON API.
///
/// Calls carry the token of the service account of the container, and
/// signed addresses are signed by that same account through IAM: no key
/// file anywhere. The protocol of Cloud Storage, its addresses, its
/// listings, its resumable uploads and its signed addresses, runs in Rust
/// (the services of the engine), the same for every language. Against an emulator, calls
/// carry no token, and a signed address is the plain download address,
/// since the emulator checks no signature.
///
/// `BucketCapability.initialize` builds one for a `gs://` address.
///
/// ```dart
/// final store = await GcsObjectStore.initialize(BucketUrl.parse('gs://files') as GcsBucketUrl);
/// await store.signedUrl('users/42/contract', const Duration(minutes: 10));
/// ```
final class GcsObjectStore with ServiceResumable implements CheckedObjectStore, ResumableObjectStore {
  /// The calls to Cloud Storage, which [dispose] releases.
  final GoogleApi _api;

  /// The store in Rust.
  final ObjectStoreHandle _store;

  /// The store of [url] over [_api], whose client in Rust is [engine].
  GcsObjectStore._({required GcsBucketUrl url, required this._api, required GoogleSignedApi engine})
    : _store = ObjectStoreHandle.gcs(
        api: engine,
        emulator: url.emulator,
        public: url.publicBucket,
        private: url.privateBucket,
      );

  /// A store on the buckets [url] names.
  ///
  /// [account] gives the token of the container, unless the address names
  /// an emulator; [client] gives up after two minutes by default.
  static Future<GcsObjectStore> initialize({
    required GcsBucketUrl url,
    GoogleServiceAccount? account,
    CloudClient? client,
  }) async {
    final api = await GoogleApi.initialize(
      host: 'storage.googleapis.com',
      path: '/',
      emulator: url.emulator,
      account: account,
      client: client ?? await CloudClient.initialize(timeout: const Duration(minutes: 2)),
    );
    return GcsObjectStore._(url: url, api: api, engine: api.engine);
  }

  @override
  ObjectStoreHandle get serviceStore => _store;

  @override
  bool get isPartSigned => false;

  /// Stores [bytes] under [key], its metadata and its bytes in one
  /// multipart call.
  Future<void> _write({
    required String key,
    required Uint8List bytes,
    required Visibility visibility,
    required String contentType,
    required bool isInline,
  }) => cloudCall(
    () => _store.put(
      key: key,
      bytes: bytes,
      now: Clock.now(),
      isPrivate: visibility == Visibility.private,
      contentType: contentType,
      isInline: isInline,
    ),
  );

  /// Stores [bytes] as `key(key, visibility:).save` does: Cloud Storage computes its own checksum,
  /// so [sha256] is not sent.
  @override
  Future<void> putHashed(
    String key,
    Uint8List bytes, {
    required String sha256,
    required Visibility visibility,
    required String contentType,
    required bool isInline,
  }) => _write(key: key, bytes: bytes, visibility: visibility, contentType: contentType, isInline: isInline);

  Future<Uint8List?> _read({required String key, required Visibility visibility}) => cloudCall(
    () => _store.get(
      key: key,
      now: Clock.now(),
      isPrivate: visibility == Visibility.private,
    ),
  );

  Future<Uint8List?> _readAtMost({required String key, required Visibility visibility, required int maxBytes}) =>
      cloudCall(
        () => _store.get(
          key: key,
          now: Clock.now(),
          isPrivate: visibility == Visibility.private,
          maxBytes: maxBytes,
        ),
      );

  /// Removes each of [keys], one after the other; a key already gone is
  /// no failure.
  Future<void> _remove({required Iterable<String> keys, required Visibility visibility}) => cloudCall(
    () => _store.remove(
      keys: keys.toList(),
      now: Clock.now(),
      isPrivate: visibility == Visibility.private,
    ),
  );

  @override
  Future<PartUpload> openUpload(
    String key, {
    required Visibility visibility,
    required String contentType,
    required bool isInline,
  }) async => ServicePartUpload(
    await cloudCall(
      () => _store.openUpload(
        key,
        now: Clock.now(),
        isPrivate: visibility == Visibility.private,
        contentType: contentType,
        isInline: isInline,
      ),
    ),
  );

  @override
  Future<ObjectListing> listAfter(
    Visibility visibility,
    String after,
    int limit,
  ) async {
    RangeError.checkValueInInterval(limit, 1, 1000, 'limit');
    final page = await cloudCall(
      () => _store.listAfter(
        after: after,
        now: Clock.now(),
        isPrivate: visibility == Visibility.private,
        limit: limit,
      ),
    );
    return ObjectListing(
      objects: page.objects.map((object) => ListedObject(key: object.key, modified: object.changed)).toList(),
      isComplete: page.isComplete,
    );
  }

  @override
  Uri publicUrl(String key) => _store.publicUrl(key);

  /// The address that lets anyone read the private object [key] for
  /// [validity], signed by the account through IAM, or the plain download
  /// address against an emulator.
  @override
  Future<Uri> signedUrl({required String key, required Duration validity}) => cloudCall(
    () => _store.signedUrl(key: key, now: Clock.now(), validity: validity),
  );

  @override
  Future<void> dispose() async => _api.dispose();

  @override
  ObjectEntry key(String key, {required Visibility visibility}) => ObjectEntry(
    get: () => _read(key: key, visibility: visibility),
    save: (bytes, {required contentType, required isInline}) =>
        _write(key: key, bytes: bytes, visibility: visibility, contentType: contentType, isInline: isInline),
    getAtMost: (maxBytes) => _readAtMost(key: key, visibility: visibility, maxBytes: maxBytes),
    getRange: (start, end) => rangeOf(key: key, visibility: visibility, start: start, end: end),
  );

  @override
  ObjectEntries keys(Iterable<String> keys, {required Visibility visibility}) =>
      ObjectEntries(() => _remove(keys: keys, visibility: visibility));
}
