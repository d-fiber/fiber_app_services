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

import 'package:fiber_backend_services/src/clients/valkey/connection/valkey_client.dart';
import 'package:fiber_backend_services/src/clients/valkey/connection/valkey_url.dart';
import 'package:fiber_backend_services/src/clients/valkey/pubsub/valkey_subscriber.dart';
import 'package:fiber_backend_services/src/engine/services.dart' show followValkeyHealth;
import 'package:fiber_backend_services/src/types/errors/programming_error.dart';
import 'package:fiber_observable/fiber_observable.dart';

/// The connection to Valkey a scribe project shares, initialized once per
/// process.
///
/// A project that keeps sessions, counters or locks in Valkey wants one
/// pool for all of them, so the number of connections stays fixed whatever
/// the number of routes. Valkey is the same protocol on a VPS container, on
/// Memorystore and on ElastiCache, so only the URL changes between targets.
///
/// `Services.initialize()` calls [initialize] with `VALKEY_URL` before the
/// `initialize` of the services, and
/// checks that Valkey answers, so a server whose Valkey is unreachable
/// stops at start-up. [client] is the pool routes send their commands
/// through, and every `RealtimeClient` family publishes through it; [subscribe]
/// opens a connection of its own for a subscription.
///
/// ```dart
/// await Valkey.client.command(['SET', 'greeting', 'hello']);
/// ```
abstract final class Valkey {
  /// The client of the last [initialize], or null before it and after
  /// [dispose].
  static ValkeyClient? _client;

  /// Whether [initialize] completed and [dispose] has not run since.
  static final ObservableBoolean _isInitialized = ObservableBoolean();

  /// Whether [initialize] gave a client that [dispose] has not closed since,
  /// now and as it changes, for a feature that works with Valkey and does
  /// without it: `Valkey.isInitialized.value`.
  static Observable<bool> get isInitialized => _isInitialized.observable();

  /// The client routes use.
  ///
  /// Throws a [NotInitializedError] before [initialize].
  static ValkeyClient get client => _client ?? (throw NotInitializedError(name: 'Valkey'));

  /// Connects the client to [url] and checks that Valkey answers.
  ///
  /// Once the new client answers, the client of a previous [initialize] is
  /// closed, so that a second call moves to another address. When Valkey
  /// does not answer, the previous client stays as it was.
  ///
  /// [certificateAuthority], the PEM of `VALKEY_CA_CERT`, is the only
  /// authority trusted for the certificate of Valkey, as Memorystore needs.
  /// [sharedBy] is the number of isolates that each open a client, among
  /// which the `pool` of [url] is divided (`ValkeyUrl.parse`); a
  /// production server of several isolates passes its number of isolates.
  ///
  /// The client is the one the readiness probe of the engine checks with
  /// `PING`.
  ///
  /// Throws a [ConfigurationError] when [url] is not usable, and a
  /// [StateError] with the reason when Valkey does not answer the first
  /// `PING`.
  static Future<void> initialize(
    String url, {
    String? certificateAuthority,
    int sharedBy = 1,
  }) async {
    final address = ValkeyUrl.parse(
      raw: url,
      certificateAuthority: certificateAuthority,
      sharedBy: sharedBy,
    );
    final client = await ValkeyClient.initialize(address);
    try {
      await client.command(['PING']);
    } on Object catch (error) {
      await client.dispose();
      throw StateError('Valkey did not answer at start-up: $error');
    }
    await dispose();
    _client = client;
    _isInitialized.set(true);
    followValkeyHealth(client);
  }

  /// A subscriber to the channels matching [pattern], on a connection of
  /// its own to the same Valkey as [client].
  ///
  /// Whoever subscribes closes the subscriber; closing the client does not.
  ///
  /// Throws a [NotInitializedError] before [initialize].
  static ValkeySubscriber subscribe(
    String pattern,
    void Function(String channel, String payload) onMessage,
  ) => ValkeySubscriber(url: client.url, pattern: pattern, onMessage: onMessage);

  /// Closes the client; does nothing before [initialize].
  static Future<void> dispose() async {
    final client = _client;
    _client = null;
    _isInitialized.set(false);
    await client?.dispose();
  }
}
