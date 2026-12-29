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
import 'dart:io';

import 'package:fiber_backend_services/src/engine/services.dart';
import 'package:test/test.dart';

void main() {
  test('stores, reads and lists the objects of an S3 bucket', () async {
    final objects = <String, List<int>>{};
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      final key = request.uri.path;
      final response = request.response;
      if (request.method == 'PUT') {
        objects[key] = await request.fold<List<int>>(
          [],
          (all, chunk) => all..addAll(chunk),
        );
      } else if (request.uri.queryParameters.containsKey('list-type')) {
        response.write(
          '<ListBucketResult><IsTruncated>false</IsTruncated>'
          '${objects.keys.map((name) => '<Contents><Key>${name.split('/').last}</Key><LastModified>2026-10-22T12:00:00.000Z</LastModified></Contents>').toList().join()}'
          '</ListBucketResult>',
        );
      } else if (objects[key] case final bytes?) {
        response.add(bytes);
      } else {
        response.statusCode = 404;
      }
      await response.close();
    });
    final http = await CloudHttpClient.initialize();
    addTearDown(http.dispose);
    final chain = AwsCredentialChainHandle(
      variables: {
        'AWS_ACCESS_KEY_ID': 'AKID',
        'AWS_SECRET_ACCESS_KEY': 'secret',
      },
      client: http,
    );
    final s3 = AwsSignedApi(
      chain: chain,
      client: http,
      region: 'eu-west-3',
      service: 's3',
      isS3: true,
    );
    final store = ObjectStoreHandle.s3(
      api: s3,
      region: 'eu-west-3',
      endpoint: 'http://127.0.0.1:${server.port}',
      public: 'pub',
      private: 'priv',
    );
    final now = DateTime.utc(2026, 10, 22);

    await store.put(
      key: 'a.txt',
      bytes: utf8.encode('hello'),
      now: now,
      isPrivate: true,
      contentType: 'text/plain',
      isInline: true,
    );
    final read = await store.get(key: 'a.txt', now: now, isPrivate: true);
    final missing = await store.get(key: 'b.txt', now: now, isPrivate: true);
    final page = await store.listAfter(after: '', now: now, isPrivate: true, limit: 10);
    final signed = await store.signedUrl(
      key: 'a.txt',
      now: now,
      validity: const Duration(minutes: 5),
    );

    expect(utf8.decode(read!), 'hello');
    expect(missing, isNull);
    expect(page.objects.single.key, 'a.txt');
    expect(page.isComplete, isTrue);
    expect(
      store.publicUrl('a b.txt').toString(),
      'http://127.0.0.1:${server.port}/pub/a%20b.txt',
    );
    expect(signed.queryParameters['X-Amz-Expires'], '300');
  });

  test('resumes an upload of S3 by its handle and reads it by ranges', () async {
    final parts = <int, List<int>>{};
    List<int>? object;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      final query = request.uri.queryParameters;
      final response = request.response;
      final body = await request.fold<List<int>>(
        [],
        (all, chunk) => all..addAll(chunk),
      );
      if (request.method == 'POST' && query.containsKey('uploads')) {
        response.write(
          '<InitiateMultipartUploadResult><UploadId>up-1</UploadId>'
          '</InitiateMultipartUploadResult>',
        );
      } else if (request.method == 'PUT' && query['uploadId'] == 'up-1') {
        final number = int.parse(query['partNumber']!);
        parts[number] = body;
        response.headers.set('etag', '"t$number"');
      } else if (request.method == 'GET' && query['uploadId'] == 'up-1') {
        response.write(
          '<ListPartsResult><IsTruncated>false</IsTruncated>'
          '${[for (final MapEntry(:key, :value) in parts.entries) '<Part><PartNumber>$key</PartNumber><ETag>"t$key"</ETag><Size>${value.length}</Size></Part>'].join()}'
          '</ListPartsResult>',
        );
      } else if (request.method == 'POST' && query['uploadId'] == 'up-1') {
        object = [
          for (final number in parts.keys.toList()..sort()) ...parts[number]!,
        ];
        response.write('<CompleteMultipartUploadResult/>');
      } else if (request.method == 'GET' && object != null) {
        final range = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(
          request.headers.value('range') ?? '',
        )!;
        response
          ..statusCode = 206
          ..add(
            object!.sublist(int.parse(range[1]!), int.parse(range[2]!) + 1),
          );
      } else if (request.method == 'DELETE') {
        response.statusCode = 204;
      } else {
        response.statusCode = 404;
      }
      await response.close();
    });
    final http = await CloudHttpClient.initialize();
    addTearDown(http.dispose);
    final chain = AwsCredentialChainHandle(
      variables: {
        'AWS_ACCESS_KEY_ID': 'AKID',
        'AWS_SECRET_ACCESS_KEY': 'secret',
      },
      client: http,
    );
    final store = ObjectStoreHandle.s3(
      api: AwsSignedApi(chain: chain, client: http, region: 'eu-west-3', service: 's3', isS3: true),
      region: 'eu-west-3',
      endpoint: 'http://127.0.0.1:${server.port}',
      public: 'pub',
      private: 'priv',
    );
    final now = DateTime.utc(2026, 10, 23);

    final handle = await store.startResumable(
      key: '.uploads/k',
      now: now,
      isPrivate: true,
      contentType: 'application/octet-stream',
      isInline: false,
    );
    var offset = 0;
    var number = 1;
    for (final text in ['hel', 'lo']) {
      await store.sendResumable(
        key: '.uploads/k',
        handle: handle,
        part: utf8.encode(text),
        now: now,
        isPrivate: true,
        number: number++,
        offset: offset,
        total: 5,
        sha256: 'unsigned',
      );
      offset += text.length;
    }
    final range = await store.getRange(
      key: '.uploads/k',
      now: now,
      isPrivate: true,
      start: 1,
      end: 4,
    );
    await store.abortResumable(key: '.uploads/k', handle: handle, now: now, isPrivate: true);

    expect(handle, 'up-1');
    expect(utf8.decode(object!), 'hello');
    expect(utf8.decode(range!), 'ell');
  });
}
