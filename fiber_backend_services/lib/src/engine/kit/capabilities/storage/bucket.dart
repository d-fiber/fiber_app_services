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

import 'package:fiber_backend_services/src/engine/kit/call/call.dart';
import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';

/// The operations of a bucket, by their number in the contract.
abstract final class _Op {
  /// `BUCKET_FILE_TYPES`.
  static const int fileTypes = 0x3401;

  /// `BUCKET_RECONCILE_RANGE`.
  static const int range = 0x3402;

  /// `BUCKET_RECONCILE_SLICE`.
  static const int slice = 0x3403;

  /// `BUCKET_ORPHANS`.
  static const int orphans = 0x3404;
}

/// A type of file a bucket may accept, as the kit declares it.
///
/// ```dart
/// final png = bucketFileTypes.first;
/// print('${png.name} is served as ${png.contentType}'); // png is served as image/png
/// ```
final class BucketFileType {
  /// Its name, `png`, `jpeg`, `binary`...
  final String name;

  /// The `Content-Type` an object of this type is served with.
  final String contentType;

  /// The extensions that name it, in lower case, without the dot.
  final List<String> extensions;

  /// Its family: 0 image, 1 video, 2 audio, 3 document, 4 archive, 5
  /// other.
  final int family;

  /// Whether a browser shows it in the page rather than download it.
  final bool isShownInline;

  /// The type [name], served as [contentType], named by [extensions], of
  /// the family numbered [family], shown in the page when [isShownInline].
  const BucketFileType({
    required this.name,
    required this.contentType,
    required this.extensions,
    required this.family,
    required this.isShownInline,
  });
}

/// The table of the types and the prefix of the uploads, read once.
final class _BucketTable {
  final List<BucketFileType> types;
  final String staging;

  const _BucketTable({required this.types, required this.staging});
}

final _BucketTable _table = _readTable();

_BucketTable _readTable() {
  final answer = kitCall(op: _Op.fileTypes, write: (_) {});
  final types = <BucketFileType>[
    for (var left = answer.u32(); left > 0; left--)
      BucketFileType(
        name: answer.text(),
        contentType: answer.text(),
        extensions: List.unmodifiable(answer.texts()),
        family: answer.u8(),
        isShownInline: answer.boolean(),
      ),
  ];
  return _BucketTable(types: List.unmodifiable(types), staging: answer.text());
}

/// Every type of file a bucket may accept, in the order a host declares
/// them, read from the kit once; the list is short on purpose, each type
/// with a check of its first bytes.
///
/// ```dart
/// final served = {for (final type in bucketFileTypes) type.name: type.contentType};
/// ```
List<BucketFileType> get bucketFileTypes => _table.types;

/// The prefix of the keys under which the parts of an upload sent in parts
/// wait, `.uploads/`: no index row knows them, by design.
///
/// ```dart
/// final key = '$uploadStagingPrefix$id';
/// ```
String get uploadStagingPrefix => _table.staging;

/// Where a step of a reconciliation reads the index, as
/// [reconcileRange] answers it.
sealed class ReconcileRange {
  const ReconcileRange();
}

/// The listing holds nothing and is not complete, as a provider may
/// answer: the step ends where it started.
final class ReconcileStop extends ReconcileRange {
  /// A step that stops.
  const ReconcileStop();
}

/// The index is read after the start of the step, up to [end] when there
/// is one.
final class ReconcileRead extends ReconcileRange {
  /// The last key listed, or null once the listing reached the end of the
  /// bucket.
  final String? end;

  /// A read up to [end].
  const ReconcileRead(this.end);
}

/// Where a step reads the index once the listing is in: [isComplete] when
/// it reached the end of the bucket, [last] its last key.
///
/// ```dart
/// final range = reconcileRange(isComplete: listing.isComplete, last: listing.objects.lastOrNull?.key);
/// ```
ReconcileRange reconcileRange({required bool isComplete, required String? last}) {
  final answer = kitCall(
    op: _Op.range,
    write: (arguments) => arguments
      ..u8(isComplete ? 1 : 0)
      ..optionalText(last),
  );
  return answer.u8() == 0 ? const ReconcileStop() : ReconcileRead(answer.optionalText());
}

/// An object of a listing of a bucket, for [reconcileSlice].
final class ListedKey {
  /// Its key.
  final String key;

  /// When its provider wrote it, in microseconds since the epoch.
  final int modifiedUs;

  /// The object at [key], written by its provider at [modifiedUs]
  /// microseconds since the epoch.
  const ListedKey({required this.key, required this.modifiedUs});
}

/// A row of the index of a bucket, for [reconcileSlice] and
/// [removableOrphans].
final class IndexedKey {
  /// Its key.
  final String key;

  /// The number of its bucket, 0 public, 1 private.
  final int bucket;

  /// When it was last written, in microseconds since the epoch.
  final int updatedUs;

  /// The row of [key] in the bucket numbered [bucket], last written at
  /// [updatedUs] microseconds since the epoch.
  const IndexedKey({required this.key, required this.bucket, required this.updatedUs});
}

/// What a step of a reconciliation found.
final class ReconcileStep {
  /// The places in the listing of the objects no row of the bucket knows,
  /// older than the cutoff and not staged.
  final List<int> orphans;

  /// The places in the rows of those of the bucket whose object the step
  /// did not list, older than the cutoff.
  final List<int> missing;

  /// The key the next step starts after, or null at the end of the
  /// bucket.
  final String? next;

  /// A step whose [orphans] and [missing] are places, stopped at [next].
  const ReconcileStep({required this.orphans, required this.missing, required this.next});
}

/// What a step over the bucket numbered [bucket] finds in [listed] and
/// [rows], at most [limit] of each, read up to [end], an object or a row
/// after [cutoffUs] too recent to report, in one call of the kit.
///
/// ```dart
/// final step = reconcileSlice(bucket: 0, limit: 1000, end: null, cutoffUs: cutoff, listed: listed, rows: rows);
/// final orphans = [for (final place in step.orphans) listed[place].key];
/// ```
ReconcileStep reconcileSlice({
  required int bucket,
  required int limit,
  required String? end,
  required int cutoffUs,
  required List<ListedKey> listed,
  required List<IndexedKey> rows,
}) {
  final answer = kitCall(
    op: _Op.slice,
    write: (arguments) {
      arguments
        ..u8(bucket)
        ..u32(limit)
        ..optionalText(end)
        ..i64(cutoffUs)
        ..u32(listed.length);
      for (final object in listed) {
        arguments
          ..text(object.key)
          ..i64(object.modifiedUs);
      }
      arguments.u32(rows.length);
      for (final row in rows) {
        arguments
          ..text(row.key)
          ..u8(row.bucket)
          ..i64(row.updatedUs);
      }
    },
  );
  return ReconcileStep(orphans: _places(answer), missing: _places(answer), next: answer.optionalText());
}

/// The keys a removal of orphans may remove, as [removableOrphans]
/// answers them.
final class RemovableOrphans {
  /// The places in the keys asked, each key once.
  final List<int> places;

  /// Whether no row was read, so that the host checks the whole index is
  /// not empty before it removes anything.
  final bool isIndexChecked;

  /// The places of the keys to remove, and whether the whole index must be
  /// found not empty first.
  const RemovableOrphans({required this.places, required this.isIndexChecked});
}

/// The keys of [keys] a removal from the bucket numbered [bucket] may
/// remove, given the [rows] of the index that hold any of them.
///
/// ```dart
/// final found = removableOrphans(bucket: 0, keys: keys, rows: rows);
/// ```
RemovableOrphans removableOrphans({required int bucket, required List<String> keys, required List<IndexedKey> rows}) {
  final answer = kitCall(
    op: _Op.orphans,
    write: (arguments) {
      arguments
        ..u8(bucket)
        ..texts(keys)
        ..u32(rows.length);
      for (final row in rows) {
        arguments
          ..text(row.key)
          ..u8(row.bucket);
      }
    },
  );
  return RemovableOrphans(places: _places(answer), isIndexChecked: answer.boolean());
}

/// The next list of places of [answer].
List<int> _places(KitReader answer) =>
    List.unmodifiable([for (var left = answer.u32(); left > 0; left--) answer.u32()]);
