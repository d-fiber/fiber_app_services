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

/// What the server of this package (`server.dart`) reads of the capabilities, and
/// nothing a project imports: the clients of Valkey and Postgres, the bus of
/// the realtime families, the uploads in progress, the limits of the routes
/// and the process.
///
/// The server answers HTTP and the capabilities live here, so the server
/// reaches into them through this library rather than through `src/`, and
/// a change of what it reads shows in one place. A project imports
/// `fiber_backend_services.dart`, whose names it may rely on; these may
/// change in any release.
library;

export 'package:fiber_backend_services/src/cron/cron_capability.dart';
export 'package:fiber_backend_services/src/cron/cron_client.dart';
export 'package:fiber_backend_services/src/cron/state/postgres_state_store.dart';
export 'package:fiber_backend_services/src/cron/state/state_store.dart';
export 'package:fiber_backend_services/src/queue/queue_client.dart';
export 'package:fiber_backend_services/src/rate_limit/drivers/valkey_rate_limiter.dart';
export 'package:fiber_backend_services/src/rate_limit/rate_bucket.dart';
export 'package:fiber_backend_services/src/rate_limit/rate_decision.dart';
export 'package:fiber_backend_services/src/rate_limit/rate_limit.dart';
export 'package:fiber_backend_services/src/rate_limit/rate_limiter.dart';
export 'package:fiber_backend_services/src/rate_limit/unproven_quota.dart';
export 'package:fiber_backend_services/src/realtime/realtime_capability.dart';
export 'package:fiber_backend_services/src/auth/auth_capability.dart';
export 'package:fiber_backend_services/src/auth/auth_client.dart';
export 'package:fiber_backend_services/src/realtime/presence.dart';
export 'package:fiber_backend_services/src/realtime/realtime_bus.dart';
export 'package:fiber_backend_services/src/realtime/realtime_event.dart';
export 'package:fiber_backend_services/src/realtime/topic.dart';
export 'package:fiber_backend_services/src/support/same_secret.dart';
export 'package:fiber_backend_services/src/bucket/index/gen/database.dart';
export 'package:fiber_backend_services/src/bucket/uploads/pending_uploads.dart';
export 'package:fiber_backend_services/src/cache/drivers/valkey_cache_store.dart';
export 'package:fiber_backend_services/src/database/database_capability.dart';
export 'package:fiber_backend_services/src/clients/cloud/aws/aws_credentials.dart';
export 'package:fiber_backend_services/src/clients/cloud/http/cloud_client.dart' hide cloudCall, traceHeaders;
export 'package:fiber_backend_services/src/database/database.dart';
export 'package:fiber_backend_services/src/clients/valkey/connection/valkey_client.dart';
export 'package:fiber_backend_services/src/clients/valkey/connection/valkey_url.dart';
export 'package:fiber_backend_services/src/clients/valkey/valkey.dart';
export 'package:fiber_backend_services/src/clients/valkey/valkey_exception.dart';
export 'package:fiber_backend_services/src/environment/environment.dart';
export 'package:fiber_backend_services/src/environment/sealed_environment.dart';
export 'package:fiber_backend_services/src/diagnostics/logging/logger.dart';
export 'package:fiber_backend_services/src/diagnostics/logging/redaction.dart';
export 'package:fiber_backend_services/src/diagnostics/logging/trace_context.dart';
export 'package:fiber_backend_services/src/diagnostics/metrics/metrics.dart';
export 'package:fiber_backend_services/src/types/errors/programming_error.dart';
export 'package:fiber_backend_services/src/types/errors/refusal.dart';
export 'package:fiber_backend_services/src/types/models/json_model.dart';
export 'package:fiber_backend_services/src/types/pagination/cursor_page.dart';
export 'package:fiber_backend_services/src/types/scope/caller.dart';
export 'package:fiber_backend_services/src/types/scope/request_scope.dart';
export 'package:fiber_backend_services/src/types/scope/system.dart';
export 'package:fiber_backend_services/src/types/values/identifier.dart';
