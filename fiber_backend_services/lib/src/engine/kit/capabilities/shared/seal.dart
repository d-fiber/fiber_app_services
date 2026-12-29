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

/// The operations of `engine_kit::op` this file calls.
abstract final class _Op {
  /// `COLUMN_KEYS`.
  static const int columnKeys = 0x0101;

  /// `COLUMN_ENCRYPT`.
  static const int columnEncrypt = 0x0102;

  /// `COLUMN_DECRYPT`.
  static const int columnDecrypt = 0x0103;

  /// `SEARCH_KEY`.
  static const int searchKey = 0x0104;

  /// `BLIND_INDEX`.
  static const int blindIndex = 0x0105;

  /// `JOB_SEAL`.
  static const int jobSeal = 0x0106;

  /// `JOB_SEAL_EPHEMERAL`.
  static const int jobSealEphemeral = 0x0107;

  /// `JOB_SEAL_CLOSE`.
  static const int jobSealClose = 0x0108;

  /// `JOB_SEAL_OPEN`.
  static const int jobSealOpen = 0x0109;

  /// `SEALED_BOX`.
  static const int sealedBox = 0x010A;

  /// `SEALED_BOX_CLOSE`.
  static const int sealedBoxClose = 0x010B;

  /// `SEALED_BOX_OPEN`.
  static const int sealedBoxOpen = 0x010C;

  /// `DERIVE_KEY`.
  static const int deriveKey = 0x010D;
}

/// The keys of the encrypted columns, from `DATABASE_ENCRYPTION_KEYS`, and
/// the encryption of a column value under them.
///
/// A value is stored as `fiber1.<key>.<nonce, ciphertext and tag>`, sealed
/// with AES-256-GCM under the first key with the column, `table.column`,
/// as associated data, so a value copied into another column does not
/// open. Every key decrypts, so a key is rotated by putting a new one first.
/// The keys stay in the kit; Dart holds a handle, released once this object
/// is collected.
///
/// ```dart
/// final cipher = ColumnCipher.parse('k1:${base64.encode(key)}');
/// final stored = cipher.encrypt(value: '1 85 05', context: 'patients.id')!;
/// cipher.decrypt(stored, 'patients.id'); // DecryptedColumn('1 85 05')
/// ```
final class ColumnCipher {
  /// The handle of the keys in the kit.
  final int _handle;

  /// The keys of [spec], `id:base64,id:base64`, none when it is empty.
  ///
  /// Throws a [KitFailure] of kind setting whose message says what was
  /// expected: `id:base64 entries`, `the key k1 in base64`, `the key k1 of
  /// 32 bytes` or `the key k1 given once`.
  factory ColumnCipher.parse(String spec) => ColumnCipher._(
    kitCall(op: _Op.columnKeys, write: (arguments) => arguments.text(spec)).u64(),
  );

  /// A cipher on the keys of [_handle].
  ColumnCipher._(this._handle) {
    kitHandles.attach(this, _handle);
  }

  /// [value] encrypted for the column [context], or null when this cipher
  /// has no key.
  String? encrypt({required String value, required String context}) => kitCall(
    op: _Op.columnEncrypt,
    write: (arguments) => arguments
      ..u64(_handle)
      ..text(value)
      ..text(context),
  ).optionalText();

  /// What the stored text [stored] of the column [context] holds.
  ColumnValue decrypt(String stored, String context) {
    final reader = kitCall(
      op: _Op.columnDecrypt,
      write: (arguments) => arguments
        ..u64(_handle)
        ..text(stored)
        ..text(context),
    );
    return switch (reader.u8()) {
      0 => DecryptedColumn(reader.text()),
      1 => const NotEncryptedColumn(),
      2 => UnknownColumnKey(reader.text()),
      _ => const AlteredColumn(),
    };
  }
}

/// What [ColumnCipher.decrypt] found in a stored value.
sealed class ColumnValue {
  /// A finding.
  const ColumnValue();
}

/// The value, decrypted.
final class DecryptedColumn extends ColumnValue {
  /// The decrypted value.
  final String value;

  /// The finding of [value].
  const DecryptedColumn(this.value);
}

/// A text that is not a value of the format, written without the keys.
final class NotEncryptedColumn extends ColumnValue {
  /// The finding.
  const NotEncryptedColumn();
}

/// A value encrypted with a key the cipher does not hold.
final class UnknownColumnKey extends ColumnValue {
  /// The identifier of the key the value names.
  final String id;

  /// The finding of the key [id].
  const UnknownColumnKey(this.id);
}

/// A value that does not open: altered, or written for another column.
final class AlteredColumn extends ColumnValue {
  /// The finding.
  const AlteredColumn();
}

/// The key of the blind indexes, from `DATABASE_SEARCH_KEY`.
///
/// An encrypted value differs each time it is written, so a query cannot
/// look a value up by its ciphertext; a blind index, an HMAC-SHA256 of the
/// column, a zero byte and the value, lets an equality find the row without
/// the database learning the value.
///
/// ```dart
/// final key = SearchIndexKey.parse(base64.encode(key))!;
/// key.index(value: 'ada@example.com', context: 'customers.email'); // the same text each time
/// ```
final class SearchIndexKey {
  /// The handle of the key in the kit.
  final int _handle;

  /// A key on [_handle].
  SearchIndexKey._(this._handle) {
    kitHandles.attach(this, _handle);
  }

  /// The key in [spec], 32 bytes in base64, or null when it is empty.
  ///
  /// Throws a [KitFailure] of kind setting saying `a key in base64` or `a
  /// key of 32 bytes`.
  static SearchIndexKey? parse(String spec) {
    final handle = kitCall(
      op: _Op.searchKey,
      write: (arguments) => arguments.text(spec),
    ).u64();
    return handle == 0 ? null : SearchIndexKey._(handle);
  }

  /// The blind index of [value] in the column [context], base64url without
  /// padding.
  String index({required String value, required String context}) => kitCall(
    op: _Op.blindIndex,
    write: (arguments) => arguments
      ..u64(_handle)
      ..text(value)
      ..text(context),
  ).text();
}

/// The seal of the jobs of the mail and of the SMS, under keys derived from
/// `DATABASE_ENCRYPTION_KEYS` with HKDF-SHA256.
///
/// A sealed job is `<key>.<nonce, ciphertext and tag>`, with the name of
/// its queue as associated data, so a job copied into another queue does
/// not open.
///
/// ```dart
/// final seal = JobCipher.parse('k1:${base64.encode(key)}');
/// final sealed = seal.seal('{"to":"+33612345678"}', 'sms');
/// seal.unseal(sealed, 'sms'); // OpenedJob('{"to":"+33612345678"}')
/// ```
final class JobCipher {
  /// The handle of the keys in the kit.
  final int _handle;

  /// The seal of the keys of [spec].
  ///
  /// Throws a [KitFailure] of kind setting for the refusals of
  /// [ColumnCipher.parse], and `id:base64 entries` for an empty spec.
  factory JobCipher.parse(String spec) => JobCipher._(
    kitCall(op: _Op.jobSeal, write: (arguments) => arguments.text(spec)).u64(),
  );

  /// A seal on a random key only this process holds.
  factory JobCipher.ephemeral() => JobCipher._(kitCall(op: _Op.jobSealEphemeral, write: (_) {}).u64());

  /// A seal on [_handle].
  JobCipher._(this._handle) {
    kitHandles.attach(this, _handle);
  }

  /// [plain] sealed for [purpose], the name of the queue it waits in.
  String seal({required String plain, required String purpose}) => kitCall(
    op: _Op.jobSealClose,
    write: (arguments) => arguments
      ..u64(_handle)
      ..text(plain)
      ..text(purpose),
  ).text();

  /// What [sealed] holds for [purpose].
  JobOpening unseal(String sealed, String purpose) {
    final reader = kitCall(
      op: _Op.jobSealOpen,
      write: (arguments) => arguments
        ..u64(_handle)
        ..text(sealed)
        ..text(purpose),
    );
    return switch (reader.u8()) {
      0 => OpenedJob(reader.text()),
      1 => const UnknownJobKey(),
      _ => const UnreadableJob(),
    };
  }
}

/// What [JobCipher.unseal] found in a sealed job.
sealed class JobOpening {
  /// A finding.
  const JobOpening();
}

/// The text the job holds.
final class OpenedJob extends JobOpening {
  /// The text sealed.
  final String text;

  /// The finding of [text].
  const OpenedJob(this.text);
}

/// A job sealed under a key this seal does not hold yet.
final class UnknownJobKey extends JobOpening {
  /// The finding.
  const UnknownJobKey();
}

/// A job that does not open: altered, sealed for another queue, or not
/// sealed at all.
final class UnreadableJob extends JobOpening {
  /// The finding.
  const UnreadableJob();
}

/// A box that seals bytes under a key derived from a secret and a purpose,
/// for the secrets `auth` reads back.
///
/// The key is [deriveKey] of the secret and `sealed <purpose>`; a sealed
/// value is the nonce, the ciphertext and the tag in base64url, with a
/// context such as the row as associated data.
///
/// ```dart
/// final box = SecretBox(secret: tokenSecret, purpose: 'totp v1');
/// final sealed = box.seal(secret, 'account:$id');
/// box.unseal(sealed, 'account:$id'); // secret
/// ```
final class SecretBox {
  /// The handle of the key in the kit.
  final int _handle;

  /// A box keyed by [secret] for [purpose].
  SecretBox({required String secret, required String purpose})
    : _handle = kitCall(
        op: _Op.sealedBox,
        write: (arguments) => arguments
          ..text(secret)
          ..text(purpose),
      ).u64() {
    kitHandles.attach(this, _handle);
  }

  /// [plain] sealed for [context].
  String seal({required List<int> plain, required String context}) => kitCall(
    op: _Op.sealedBoxClose,
    write: (arguments) => arguments
      ..u64(_handle)
      ..bytes(plain)
      ..text(context),
  ).text();

  /// The bytes [sealed] holds for [context], or null when it does not open.
  Uint8List? unseal({required String sealed, required String context}) {
    final reader = kitCall(
      op: _Op.sealedBoxOpen,
      write: (arguments) => arguments
        ..u64(_handle)
        ..text(sealed)
        ..text(context),
    );
    return reader.boolean() ? reader.bytes() : null;
  }
}

/// A key of 32 bytes for [purpose], derived from [secret] with HKDF-SHA256
/// extracted under the salt `scribe-auth`.
///
/// ```dart
/// deriveKey(sessionSecret, 'access-token v1').length; // 32
/// ```
Uint8List deriveKey(String secret, String purpose) => kitCall(
  op: _Op.deriveKey,
  write: (arguments) => arguments
    ..text(secret)
    ..text(purpose),
).bytes();
