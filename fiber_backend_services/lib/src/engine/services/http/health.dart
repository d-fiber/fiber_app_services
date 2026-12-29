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
import 'package:fiber_backend_services/src/engine/services/clients/postgres/postgres.dart';
import 'package:fiber_backend_services/src/engine/services/clients/valkey/valkey_client.dart';

/// The operations of `engine_services` this file calls.
abstract final class _Op {
  /// `HEALTH_FOLLOW`.
  static const int follow = 0x2020;
}

/// Has the readiness probe of the engine, `/_health/ready`, check [pool]
/// with `SELECT 1`.
///
/// The engine answers the probe itself, on the threads of the process:
/// every pool and client followed must answer within two seconds, and
/// Postgres or Valkey with none followed fails, since a server is not
/// ready before it initialized its database and its Valkey. A pool that
/// is disposed of is forgotten.
///
/// ```dart
/// followDatabaseHealth(pool);
/// ```
void followDatabaseHealth(PostgresPoolHandle pool) => _follow(service: 0, handle: pool.handle);

/// Has the readiness probe of the engine check [client] with `PING`, as
/// [followDatabaseHealth] says.
///
/// ```dart
/// followValkeyHealth(client);
/// ```
void followValkeyHealth(ValkeyClient client) => _follow(service: 1, handle: client.handle);

/// Follows the [handle] of a pool (0) or a client (1) of [service].
void _follow({required int service, required int handle}) => kitCall(
  op: _Op.follow,
  write: (arguments) => arguments
    ..u8(service)
    ..u64(handle),
).end();
