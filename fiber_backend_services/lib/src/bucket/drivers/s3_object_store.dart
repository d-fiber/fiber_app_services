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
import 'package:fiber_backend_services/src/clients/cloud/aws/aws_api.dart';
import 'package:fiber_backend_services/src/clients/cloud/aws/aws_credential_chain.dart';
import 'package:fiber_backend_services/src/clients/cloud/http/cloud_client.dart';
import 'package:fiber_backend_services/src/engine/services.dart' show AwsSignedApi, ObjectStoreHandle;
import 'package:fiber_backend_services/src/types/values/clock.dart';

/// An [ObjectStore] on the S3 API: SeaweedFS on the VPS, S3 on AWS.
///
/// With an endpoint the bucket goes in the path, as SeaweedFS expects;
/// without one it goes in the host, as S3 prefers. Requests are signed with
/// the keys of the address, or with the role of the container. The S3
/// protocol, its addresses, its listings, its uploads in parts and its
/// resumable uploads ([ServiceResumable]), runs in
/// Rust (the services of the engine), the same for every language.
///
/// `BucketCapability.initialize` builds one for an `s3://` address.
///
/// ```dart
/// final store = await S3ObjectStore.initialize(
///   BucketUrl.parse('s3://files?region=eu-west-3') as S3BucketUrl,
/// );
/// await store.key('users/42/avatar', visibility: Visibility.public).get();
/// ```
final class S3ObjectStore with ServiceResumable implements CheckedObjectStore, ResumableObjectStore {
  /// The signed calls to S3, which [dispose] releases.
  final AwsApi _api;

  /// The store in Rust.
  final ObjectStoreHandle _store;

  /// The store of [url] over [_api], whose client in Rust is [engine].
  S3ObjectStore._({required S3BucketUrl url, required this._api, required AwsSignedApi engine})
    : _store = ObjectStoreHandle.s3(
        api: engine,
        region: url.region,
        endpoint: url.endpoint?.toString(),
        public: url.publicBucket,
        private: url.privateBucket,
      );

  /// A store on the buckets [url] names.
  ///
  /// [credentials] default to the keys of the address, or to the chain of
  /// the container when it has none; [client] gives up after two minutes
  /// by default.
  static Future<S3ObjectStore> initialize({
    required S3BucketUrl url,
    AwsCredentialChain? credentials,
    CloudClient? client,
  }) async {
    final api = await AwsApi.initializeS3(
      region: url.region,
      credentials:
          credentials ??
          await AwsCredentialChain.initialize(
            environment: url.accessKey == null
                ? null
                : {
                    'AWS_ACCESS_KEY_ID': url.accessKey!,
                    'AWS_SECRET_ACCESS_KEY': url.secretKey!,
                  },
          ),
      client: client ?? await CloudClient.initialize(timeout: const Duration(minutes: 2)),
    );
    return S3ObjectStore._(url: url, api: api, engine: api.engine);
  }

  @override
  ObjectStoreHandle get serviceStore => _store;

  @override
  bool get isPartSigned => true;

  Future<void> _write({
    required String key,
    required Uint8List bytes,
    required Visibility visibility,
    required String contentType,
    required bool isInline,
  }) =>
      _put(key: key, bytes: bytes, sha256: null, visibility: visibility, contentType: contentType, isInline: isInline);

  @override
  Future<void> putHashed(
    String key,
    Uint8List bytes, {
    required String sha256,
    required Visibility visibility,
    required String contentType,
    required bool isInline,
  }) => _put(
    key: key,
    bytes: bytes,
    sha256: sha256,
    visibility: visibility,
    contentType: contentType,
    isInline: isInline,
  );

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

  /// Removes each of [keys], eight at a time, so that a batch removes in a
  /// few round trips; a key already gone is no failure.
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

  @override
  Future<Uri> signedUrl({required String key, required Duration validity}) => cloudCall(
    () => _store.signedUrl(key: key, now: Clock.now(), validity: validity),
  );

  @override
  Future<void> dispose() async => _api.dispose();

  /// Stores [bytes] under [key], signed over [sha256] when it is given.
  Future<void> _put({
    required String key,
    required Uint8List bytes,
    required String? sha256,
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
      sha256: sha256,
    ),
  );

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
