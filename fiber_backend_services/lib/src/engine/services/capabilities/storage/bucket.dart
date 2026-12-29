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

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';
import 'package:fiber_backend_services/src/engine/services/call/mailbox.dart';
import 'package:fiber_backend_services/src/engine/services/clients/cloud/signed_calls.dart';
import 'package:fiber_backend_services/src/engine/services/clients/http/cloud_http_client.dart';

/// The operations of `engine_services` this file calls.
abstract final class _Op {
  /// `BUCKET_S3`.
  static const int s3 = 0x10C0;

  /// `BUCKET_GCS`.
  static const int gcs = 0x10C1;

  /// `BUCKET_PUBLIC_URL`.
  static const int publicUrl = 0x10C2;

  /// `BUCKET_PUT`.
  static const int put = 0x10C3;

  /// `BUCKET_GET`.
  static const int get = 0x10C4;

  /// `BUCKET_REMOVE`.
  static const int remove = 0x10C5;

  /// `BUCKET_LIST`.
  static const int list = 0x10C6;

  /// `BUCKET_SIGNED_URL`.
  static const int signedUrl = 0x10C7;

  /// `BUCKET_UPLOAD_OPEN`.
  static const int uploadOpen = 0x10C8;

  /// `BUCKET_UPLOAD_SEND`.
  static const int uploadSend = 0x10C9;

  /// `BUCKET_UPLOAD_COMPLETE`.
  static const int uploadComplete = 0x10CA;

  /// `BUCKET_UPLOAD_ABORT`.
  static const int uploadAbort = 0x10CB;

  /// `BUCKET_GET_RANGE`.
  static const int getRange = 0x10CC;

  /// `BUCKET_RESUMABLE_OPEN`.
  static const int resumableOpen = 0x10CD;

  /// `BUCKET_RESUMABLE_SEND`.
  static const int resumableSend = 0x10CE;

  /// `BUCKET_RESUMABLE_ABORT`.
  static const int resumableAbort = 0x10CF;
}

/// A page of the objects of a bucket: each key and when its object last
/// changed, and whether no object follows the last.
///
/// ```dart
/// final page = await store.listAfter('', now: now, private: true, limit: 1000);
/// for (final object in page.objects) print(object.key);
/// if (!page.isComplete) await store.listAfter(page.objects.last.key, ...);
/// ```
final class ObjectPage {
  /// The objects, in the order of their keys.
  final List<ObjectEntry> objects;

  /// Whether no object follows the last of [objects].
  final bool isComplete;

  /// The [objects] of one page, the last page when [isComplete].
  const ObjectPage({required this.objects, required this.isComplete});
}

/// An object a page lists: its [key] and when it last changed.
///
/// ```dart
/// final old = page.objects.where((object) => object.changed.isBefore(cutoff));
/// ```
final class ObjectEntry {
  /// The key of the object.
  final String key;

  /// When the object last changed, in UTC.
  final DateTime changed;

  /// The object of [key], last changed at [changed].
  const ObjectEntry({required this.key, required this.changed});
}

/// The object store of a bucket, run in Rust by `fiber_scribe_core/services`: S3
/// or Cloud Storage, its public and private buckets, written once for every
/// language.
///
/// Every call carries the time the host gives, so that its tests drive the
/// clock of a signature. A failure throws as the signed calls do: a
/// [CloudHttpFailure], or a [CloudConfigurationInvalid] for a signed
/// address whose validity is under a second or over seven days.
///
/// ```dart
/// final store = ObjectStoreHandle.s3(api: s3, region: 'eu-west-3', public: 'pub', private: 'priv');
/// await store.put(key: 'a.txt', bytes: bytes, now: DateTime.now(), isPrivate: true, contentType: 'text/plain', isInline: true);
/// ```
final class ObjectStoreHandle {
  /// The number of the store in Rust.
  final int _handle;

  /// The store of S3 over [api], in [region], at [endpoint] for a store
  /// that speaks its API.
  ObjectStoreHandle.s3({
    required AwsSignedApi api,
    required String region,
    required String public,
    required String private,
    String? endpoint,
  }) : _handle = kitCall(
         op: _Op.s3,
         write: (arguments) => arguments
           ..u64(api.handle)
           ..text(region)
           ..optionalText(endpoint)
           ..text(public)
           ..text(private),
       ).u64() {
    kitHandles.attach(this, _handle);
  }

  /// The store of Cloud Storage over [api], at [emulator] when it is not
  /// Google.
  ObjectStoreHandle.gcs({
    required GoogleSignedApi api,
    required String public,
    required String private,
    String? emulator,
  }) : _handle = kitCall(
         op: _Op.gcs,
         write: (arguments) => arguments
           ..u64(api.handle)
           ..optionalText(emulator)
           ..text(public)
           ..text(private),
       ).u64() {
    kitHandles.attach(this, _handle);
  }

  /// The address where anyone reads the public object [key].
  Uri publicUrl(String key) => Uri.parse(
    kitCall(
      op: _Op.publicUrl,
      write: (arguments) => arguments
        ..u64(_handle)
        ..text(key),
    ).text(),
  );

  /// Stores [bytes] under [key], with [contentType], shown in a browser
  /// when [isInline]; S3 signs over [sha256] when it is given.
  Future<void> put({
    required String key,
    required List<int> bytes,
    required DateTime now,
    required bool isPrivate,
    required String contentType,
    required bool isInline,
    String? sha256,
  }) => _call(
    op: _Op.put,
    now: now,
    write: (arguments) => arguments
      ..u8(isPrivate ? 1 : 0)
      ..text(key)
      ..text(contentType)
      ..u8(isInline ? 1 : 0)
      ..bytes(bytes)
      ..optionalText(sha256),
    read: (_) {},
  );

  /// The bytes of [key], at most [maxBytes] when given, or null when there
  /// is no such object.
  Future<Uint8List?> get({
    required String key,
    required DateTime now,
    required bool isPrivate,
    int? maxBytes,
  }) => _call(
    op: _Op.get,
    now: now,
    write: (arguments) {
      arguments
        ..u8(isPrivate ? 1 : 0)
        ..text(key)
        ..u8(maxBytes == null ? 0 : 1);
      if (maxBytes != null) arguments.u64(maxBytes);
    },
    read: (answer) => answer.boolean() ? answer.bytes() : null,
  );

  /// Removes each of [keys]; a key already gone is no failure.
  Future<void> remove({
    required List<String> keys,
    required DateTime now,
    required bool isPrivate,
  }) => _call(
    op: _Op.remove,
    now: now,
    write: (arguments) => arguments
      ..u8(isPrivate ? 1 : 0)
      ..texts(keys),
    read: (_) {},
  );

  /// The objects whose keys follow [after], at most [limit], 1 to 1000.
  Future<ObjectPage> listAfter({
    required String after,
    required DateTime now,
    required bool isPrivate,
    required int limit,
  }) => _call(
    op: _Op.list,
    now: now,
    write: (arguments) => arguments
      ..u8(isPrivate ? 1 : 0)
      ..text(after)
      ..u32(limit),
    read: (answer) {
      final objects = [
        for (var index = answer.u32(); index > 0; index--)
          ObjectEntry(
            key: answer.text(),
            changed: DateTime.fromMillisecondsSinceEpoch(answer.i64(), isUtc: true),
          ),
      ];
      return ObjectPage(objects: objects, isComplete: answer.boolean());
    },
  );

  /// The address that lets anyone read the private object [key] for
  /// [validity].
  Future<Uri> signedUrl({
    required String key,
    required DateTime now,
    required Duration validity,
  }) => _call(
    op: _Op.signedUrl,
    now: now,
    write: (arguments) => arguments
      ..text(key)
      ..i64(validity.inMilliseconds),
    read: (answer) => Uri.parse(answer.text()),
  );

  /// Opens an upload in parts of [key].
  Future<PartUploadHandle> startUpload(
    String key, {
    required DateTime now,
    required bool isPrivate,
    required String contentType,
    required bool isInline,
  }) => _call(
    op: _Op.uploadOpen,
    now: now,
    write: (arguments) => arguments
      ..u8(isPrivate ? 1 : 0)
      ..text(key)
      ..text(contentType)
      ..u8(isInline ? 1 : 0),
    read: (answer) => PartUploadHandle._(answer.u64()),
  );

  /// The bytes of [key] from [start] up to [end] excluded, 16 MiB at
  /// most, or null when there is no such object; fewer when the object
  /// ends sooner.
  Future<Uint8List?> getRange({
    required String key,
    required DateTime now,
    required bool isPrivate,
    required int start,
    required int end,
  }) => _call(
    op: _Op.getRange,
    now: now,
    write: (arguments) => arguments
      ..u8(isPrivate ? 1 : 0)
      ..text(key)
      ..u64(start)
      ..u64(end),
    read: (answer) => answer.boolean() ? answer.bytes() : null,
  );

  /// Opens an upload of [key] that any process resumes by the handle this
  /// answers: the identifier of an upload in parts of S3, or the path and
  /// query of a session of Cloud Storage.
  Future<String> startResumable({
    required String key,
    required DateTime now,
    required bool isPrivate,
    required String contentType,
    required bool isInline,
  }) => _call(
    op: _Op.resumableOpen,
    now: now,
    write: (arguments) => arguments
      ..u8(isPrivate ? 1 : 0)
      ..text(key)
      ..text(contentType)
      ..u8(isInline ? 1 : 0),
    read: (answer) => answer.text(),
  );

  /// Sends [part], the part numbered [number] from 1 that starts at
  /// [offset] of a file of [total] bytes, to the upload [handle] of [key];
  /// the part that ends the file closes the object.
  ///
  /// A part sent again after its answer was lost is no failure. Throws a
  /// [StateError] when the store no longer knows the upload, or holds parts
  /// that do not add up to [total].
  Future<void> sendResumable({
    required String key,
    required String handle,
    required List<int> part,
    required DateTime now,
    required bool isPrivate,
    required int number,
    required int offset,
    required int total,
    required String sha256,
  }) => _call(
    op: _Op.resumableSend,
    now: now,
    write: (arguments) => arguments
      ..u8(isPrivate ? 1 : 0)
      ..text(key)
      ..text(handle)
      ..u32(number)
      ..u64(offset)
      ..u64(total)
      ..bytes(part)
      ..text(sha256),
    read: (_) {},
  );

  /// Abandons the upload [handle] of [key]; one the store no longer knows
  /// is no failure.
  Future<void> abortResumable({
    required String key,
    required String handle,
    required DateTime now,
    required bool isPrivate,
  }) => _call(
    op: _Op.resumableAbort,
    now: now,
    write: (arguments) => arguments
      ..u8(isPrivate ? 1 : 0)
      ..text(key)
      ..text(handle),
    read: (_) {},
  );

  /// The value [read] reads from the answer of [op] on this store at [now].
  Future<T> _call<T>({
    required int op,
    required DateTime now,
    required void Function(KitWriter arguments) write,
    required T Function(KitReader answer) read,
  }) => _ask(
    op: op,
    write: (arguments) {
      arguments
        ..u64(_handle)
        ..i64(now.millisecondsSinceEpoch);
      write(arguments);
    },
    read: read,
  );
}

/// An upload in parts, opened by [ObjectStoreHandle.startUpload]: its parts
/// sent in order, then the last, which closes the object.
final class PartUploadHandle {
  /// The number of the upload in Rust.
  final int _handle;

  /// The upload numbered [_handle] in Rust.
  PartUploadHandle._(this._handle) {
    kitHandles.attach(this, _handle);
  }

  /// Sends the next [part], hashed [sha256].
  Future<void> send({
    required List<int> part,
    required String sha256,
    required DateTime now,
  }) => _part(op: _Op.uploadSend, part: part, sha256: sha256, now: now);

  /// Sends the last [part], hashed [sha256], and closes the object.
  Future<void> complete({
    required List<int> part,
    required String sha256,
    required DateTime now,
  }) => _part(op: _Op.uploadComplete, part: part, sha256: sha256, now: now);

  /// Abandons the upload.
  Future<void> abort(DateTime now) => _ask(
    op: _Op.uploadAbort,
    write: (arguments) => arguments
      ..u64(_handle)
      ..i64(now.millisecondsSinceEpoch),
    read: (_) {},
  );

  /// Sends [part] by [op].
  Future<void> _part({required int op, required List<int> part, required String sha256, required DateTime now}) => _ask(
    op: op,
    write: (arguments) => arguments
      ..u64(_handle)
      ..i64(now.millisecondsSinceEpoch)
      ..bytes(part)
      ..text(sha256),
    read: (_) {},
  );
}

/// The value [read] reads from the answer of [op], or the failure it names.
Future<T> _ask<T>({
  required int op,
  required void Function(KitWriter arguments) write,
  required T Function(KitReader answer) read,
}) async {
  final answer = await ServiceMailbox.call(op, write);
  final code = answer.u8();
  if (code == 0) {
    final value = read(answer);
    answer.end();
    return value;
  }
  switch (code) {
    case 1:
      throw CloudHttpRefused(answer.u32(), answer.text());
    case 2:
      throw CloudHttpUnavailable(answer.text());
    case 4:
      throw CloudHttpTimedOut(answer.text());
    case 5:
      throw CloudConfigurationMissing(answer.text());
    case 6:
      throw CloudConfigurationInvalid(variable: answer.text(), expected: answer.text());
    default:
      throw StateError(answer.text());
  }
}
