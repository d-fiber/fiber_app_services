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

import 'package:fiber_backend_services/src/engine/kit/call/codec.dart';
import 'package:fiber_backend_services/src/engine/services/call/mailbox.dart';
import 'package:fiber_backend_services/src/engine/services/clients/valkey/valkey_exception.dart';
import 'package:fiber_backend_services/src/engine/services/clients/valkey/valkey_url.dart';

/// A connection of its own that listens to every Valkey channel matching a
/// pattern, and reopens itself when it breaks.
///
/// The subscription runs in Rust: it subscribes with `PSUBSCRIBE`, pings an
/// idle connection every 30 seconds so that one a network device dropped
/// is noticed, and reconnects after each break, waiting from 100 ms up to
/// 5 s between failed attempts. Each message comes back through the mailbox
/// of the isolate. Valkey Pub/Sub keeps nothing: a message published while
/// this subscriber reconnects is lost, and a listener that cannot afford it
/// needs a queue instead. A subscribed connection carries nothing else, so
/// it never takes a connection of a client.
///
/// ```dart
/// final subscriber = ValkeySubscriber(url: url, pattern: 'rt:*', onMessage: (channel, payload) {
///   print('$channel: $payload');
/// });
/// await subscriber.ready;
/// await client.command(['PUBLISH', 'rt:orders', '{}']);
/// await subscriber.close();
/// ```
final class ValkeySubscriber {
  /// `VALKEY_SUBSCRIBE`.
  static const int _subscribe = 0x1024;

  /// Where the subscription connects.
  final ValkeyUrl url;

  /// The glob of channels listened to, as `PSUBSCRIBE` reads it.
  final String pattern;

  /// What receives each message, called in the order Valkey sends them.
  final void Function(String channel, String payload) onMessage;

  /// What runs after each subscription that follows a break, the first one
  /// left out, or null.
  ///
  /// The messages published between the break and the new subscription
  /// are lost, so a listener that holds state built from them learns here
  /// that it has a gap.
  final void Function()? onResubscribed;

  /// What receives the error of each break or failed attempt, or null; the
  /// subscriber keeps trying all the same.
  final void Function(ValkeyException error)? onBroken;

  /// The subscription in Rust.
  late final ServiceStream _stream;

  /// What [ready] answers before the first attempt settles.
  final Completer<void> _subscribed = Completer();

  /// The outcome of the latest attempt, or null before the first one
  /// settles.
  Future<void>? _state;

  /// Whether [close] was called.
  bool _isClosed = false;

  /// A subscriber to the channels of [url] matching [pattern], which hands
  /// each message to [onMessage] with the channel it was published on.
  ///
  /// It connects right away. A failure of the first attempt fails [ready],
  /// which nobody has to await: it is never reported as an unhandled
  /// error. [onResubscribed] runs after each subscription that follows a
  /// break, and [onBroken] with the error of each break or failed attempt.
  ValkeySubscriber({
    required this.url,
    required this.pattern,
    required this.onMessage,
    this.onResubscribed,
    this.onBroken,
  }) {
    _subscribed.future.ignore();
    _stream = ServiceMailbox.stream(
      _subscribe,
      (arguments) => arguments
        ..u64(url.handle)
        ..text(pattern),
      _receive,
    );
    _stream.done.then<void>(
      (_) {},
      onError: (Object error) => _settle(Future<void>.error(error)..ignore()),
    );
  }

  /// Completes once the subscription is in place, so that a message
  /// published after it is received.
  ///
  /// Before the first attempt settles, it waits for it; afterwards it
  /// answers at once with the outcome of the latest attempt, so a
  /// subscriber whose first attempt failed is ready again as soon as a
  /// later one succeeds, and one whose connection broke is not ready until
  /// it reconnects. It fails with the error of that attempt, a
  /// [ValkeyUnavailable] when Valkey cannot be reached in time and a
  /// [ValkeyCommandFailure] when it refuses the credentials, and with a
  /// [ValkeyUnavailable] once [close] was called.
  Future<void> get ready => _state ?? _subscribed.future;

  /// Stops listening and closes the connection.
  Future<void> close() async {
    if (_isClosed) return;
    _settle(
      Future<void>.error(const ValkeyUnavailable('the subscriber is closed'))..ignore(),
    );
    _isClosed = true;
    _stream.cancel();
  }

  /// Makes [outcome] what [ready] answers, completing the first attempt
  /// with it when it is still unsettled; does nothing once closed.
  void _settle(Future<void> outcome) {
    if (_isClosed) return;
    if (!_subscribed.isCompleted) _subscribed.complete(outcome);
    _state = outcome;
  }

  /// Handles an event of the subscription: in place, a message, or a
  /// break.
  void _receive(KitReader event) {
    switch (event.u8()) {
      case 0:
        final isResubscribed = _state != null;
        _settle(Future<void>.value());
        if (isResubscribed && !_isClosed) onResubscribed?.call();
      case 1:
        final channel = event.text();
        final payload = event.text();
        if (!_isClosed) onMessage(channel, payload);
      default:
        final kind = event.u8();
        final message = event.text();
        final error = kind == 1 ? ValkeyCommandFailure(message) : ValkeyUnavailable(message);
        _settle(Future<void>.error(error)..ignore());
        if (!_isClosed) onBroken?.call(error);
    }
  }
}
