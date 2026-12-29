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

part of '../wire.dart';

/// A reader of bytes from the engine, which refuses to read past them.
final class _Reader {
  /// The bytes.
  final Uint8List _bytes;

  /// The bytes as numbers.
  final ByteData _data;

  /// Where the next read starts.
  var _at = 0;

  /// A reader at the start of [_bytes].
  _Reader(this._bytes) : _data = ByteData.sublistView(_bytes);

  /// The request the bytes hold, every byte read.
  DecodedRequest request() {
    final route = _u32();
    final methodNumber = _u8();
    if (methodNumber >= methods.length) {
      throw FormatException('an unknown method $methodNumber');
    }
    final method = methods[methodNumber];
    final isHttps = _u8() == 1;
    final version = _versions[_u8().clamp(0, 3)];
    final flags = _u8();
    final path = _text();
    final query = _optionalText();
    final host = _optionalText();
    final clientIp = _text();
    final peerIp = _text();
    final peerPort = _u16();
    final requestId = _text();
    final trace = flags & 8 != 0
        ? TraceSpan(traceId: _text(), spanId: _text(), traceparent: _text(), tracestate: _optionalText())
        : null;
    final pattern = _optionalText();
    final params = <String, String>{};
    for (var count = _u16(); count > 0; count--) {
      params[_text()] = _text();
    }
    final headers = <HeaderField>[];
    for (var count = _u16(); count > 0; count--) {
      headers.add(HeaderField(name: _text(), value: _latin1()));
    }
    final protocols = <String>[
      for (var count = _u16(); count > 0; count--) _text(),
    ];
    final body = flags & 2 != 0 ? _bytesCopy() : null;
    if (_at != _bytes.length) {
      throw const FormatException('bytes left after a request');
    }
    return DecodedRequest(
      head: RequestHead(
        route: route,
        method: method,
        isHttps: isHttps,
        version: version,
        isWebSocketOpened: flags & 1 != 0,
        isBodyStreamed: flags & 4 != 0,
        path: path,
        query: query,
        host: host,
        clientIp: clientIp,
        peerIp: peerIp,
        peerPort: peerPort,
        requestId: requestId,
        trace: trace,
        pattern: pattern,
        params: params,
        headers: headers,
        protocols: protocols,
      ),
      body: body,
    );
  }

  /// Checks that [length] more bytes remain.
  void _need(int length) {
    if (_at + length > _bytes.length) {
      throw const FormatException('bytes cut short');
    }
  }

  /// The next `u8`.
  int _u8() {
    _need(1);
    return _data.getUint8(_at++);
  }

  /// The next `u16`.
  int _u16() {
    _need(2);
    final value = _data.getUint16(_at, Endian.little);
    _at += 2;
    return value;
  }

  /// The next `u32`.
  int _u32() {
    _need(4);
    final value = _data.getUint32(_at, Endian.little);
    _at += 4;
    return value;
  }

  /// The start of the next length-prefixed value, checked against the
  /// bytes left; [_at] is then just past its end.
  int _span() {
    final length = _u32();
    _need(length);
    final start = _at;
    _at += length;
    return start;
  }

  /// The next text, UTF-8.
  String _text() {
    final start = _span();
    return utf8.decode(Uint8List.sublistView(_bytes, start, _at));
  }

  /// The next optional text, null when it is marked absent.
  String? _optionalText() {
    _need(4);
    if (_data.getUint32(_at, Endian.little) == _absent) {
      _at += 4;
      return null;
    }
    return _text();
  }

  /// The next bytes as Latin-1 text, a character per byte.
  String _latin1() {
    final start = _span();
    return String.fromCharCodes(_bytes, start, _at);
  }

  /// The next `i64`.
  int _i64() {
    _need(8);
    final value = _data.getInt64(_at, Endian.little);
    _at += 8;
    return value;
  }

  /// The next `f64`.
  double _f64() {
    _need(8);
    final value = _data.getFloat64(_at, Endian.little);
    _at += 8;
    return value;
  }

  /// The line of the log the bytes hold.
  LogRecord log() {
    final level = LogLevel.values[_u8().clamp(0, 3)];
    final logger = _text();
    final message = _text();
    final fields = <String, Object>{};
    for (var count = _u16(); count > 0; count--) {
      final name = _text();
      fields[name] = switch (_u8()) {
        0 => _text(),
        1 => _i64(),
        2 => _f64(),
        final kind => throw FormatException('a field of an unknown kind $kind'),
      };
    }
    return LogRecord(level: level, logger: logger, message: message, fields: fields);
  }

  /// The next bytes, copied out of the buffer the engine will free.
  Uint8List _bytesCopy() {
    final start = _span();
    return Uint8List.fromList(Uint8List.sublistView(_bytes, start, _at));
  }
}
