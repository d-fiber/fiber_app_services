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

import 'package:fiber_backend_services/fiber_backend_services.dart';
import 'package:services_example_services/gen/capabilities/bucket.dart';
import 'package:services_example_services/gen/capabilities/database.dart';

/// The file attached to a todo, kept in the private bucket `attachments`.
abstract interface class AttachmentService {
  /// Stores [bytes], named [filename], as the attachment of the todo [id],
  /// and answers what the bucket made of it: stored, too large, or of a
  /// type it does not take.
  Future<UploadResult> attach({required TodoId id, required Uint8List bytes, required String filename});

  /// A link that opens the attachment of the todo [id] for [validity].
  Future<Uri> link({required TodoId id, Duration validity = const Duration(minutes: 5)});

  /// Removes the attachment of the todo [id], if any.
  Future<void> detach(TodoId id);
}

/// The [AttachmentService] of the server, on the bucket `attachments`.
@Service()
final class AttachmentServiceImpl extends ServiceImpl implements AttachmentService {
  @override
  Future<UploadResult> attach({required TodoId id, required Uint8List bytes, required String filename}) =>
      upload(id: id, bytes: bytes, filename: filename);

  @override
  Future<Uri> link({required TodoId id, Duration validity = const Duration(minutes: 5)}) =>
      signUrl(id: id, validity: validity);

  @override
  Future<void> detach(TodoId id) => remove(id);
}

extension on AttachmentServiceImpl {
  Future<UploadResult> upload({required TodoId id, required Uint8List bytes, required String filename}) =>
      Bucket.attachments.upload(bytes, [id], filename: filename);

  Future<Uri> signUrl({required TodoId id, required Duration validity}) => Bucket.attachments.signedUrl([id], validity);

  Future<void> remove(TodoId id) => Bucket.attachments.remove([id]);
}
