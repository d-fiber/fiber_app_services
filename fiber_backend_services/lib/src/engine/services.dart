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

/// The clients of the services a scribe project talks to, run in Rust by
/// `fiber_scribe_core/services` and reached here through the mailbox of each
/// isolate: Valkey first.
///
/// A call that waits on the network runs as a task in Rust and answers
/// through `ServiceMailbox`, which the engine wakes once for all the
/// answers that arrive before the isolate takes them; no server is needed.
///
/// Start with `ValkeyUrl.parse` and `ValkeyClient`, and `ValkeySubscriber`
/// for a subscription.
///
/// ```dart
/// import 'package:fiber_backend_services/src/engine/services.dart';
///
/// final client = ValkeyClient(ValkeyUrl.parse('valkey://valkey:6379'));
/// await client.command(['SET', 'greeting', 'hello']);
/// await client.close();
/// ```
library;

export 'package:fiber_backend_services/src/engine/kit/call/call.dart' show KitFailure, KitFailureKind;
export 'package:fiber_backend_services/src/engine/kit/call/codec.dart' show KitReader, KitWriter;
export 'package:fiber_backend_services/src/engine/services/call/mailbox.dart'
    show ServiceLane, ServiceMailbox, ServiceStream, ServiceTask;
export 'package:fiber_backend_services/src/engine/services/capabilities/messages/sms.dart' show SmsDriverHandle;
export 'package:fiber_backend_services/src/engine/services/capabilities/messages/smtp.dart'
    show SmtpMailerHandle, SmtpProtection, SmtpSendRefused, SmtpSendUnavailable;
export 'package:fiber_backend_services/src/engine/services/capabilities/primitives/cron.dart'
    show
        CronDeclared,
        CronEnd,
        CronHandle,
        CronHeard,
        CronHeardKind,
        CronHost,
        CronLevel,
        CronLine,
        CronRefusal,
        CronRefused,
        CronStored,
        CronView;
export 'package:fiber_backend_services/src/engine/services/capabilities/primitives/queue.dart'
    show DelayedDone, ValkeyDelayedSet, ValkeyQueueKeys;
export 'package:fiber_backend_services/src/engine/services/capabilities/primitives/queue_brokers.dart'
    show BrokerMessage, QueueBrokerHandle, ValkeyBrokerHandle, ValkeyReceipt;
export 'package:fiber_backend_services/src/engine/services/capabilities/primitives/queue_sending.dart'
    show
        DeadSweep,
        DeadSweepVerdict,
        DepartingJob,
        QueueDeadTake,
        QueueDeparture,
        QueueDepartureHost,
        QueueDrainStep,
        QueueJobGate,
        QueueSendingHandle,
        QueueSendingHost,
        QueueSendingLevel,
        QueueSendingLine,
        QueueStatement,
        queueDeadTake,
        queueDrainNext,
        queueGateKeyRefusal;
export 'package:fiber_backend_services/src/engine/services/capabilities/primitives/queue_worker.dart'
    show
        QueueAdmission,
        QueueBuried,
        QueueLineStyle,
        QueueParked,
        QueueSettlement,
        QueueWorkerHandle,
        QueueWorkerHost,
        QueueWorkerLine;
export 'package:fiber_backend_services/src/engine/services/capabilities/shared/realtime.dart'
    show ValkeyKeptEvent, ValkeyRealtime, ValkeyRealtimeHeard, ValkeyReplay;
export 'package:fiber_backend_services/src/engine/services/capabilities/shared/realtime_board.dart'
    show
        PresenceBoardHandle,
        PresenceHeard,
        PresenceHolding,
        PresenceHost,
        PresenceLevel,
        PresenceLine,
        PresenceMember,
        RealtimeRoute,
        isRealtimeEvent,
        readPresenceHeard,
        realtimeReplayLimit,
        realtimeRoute;
export 'package:fiber_backend_services/src/engine/services/capabilities/storage/bucket.dart'
    show ObjectEntry, ObjectPage, ObjectStoreHandle, PartUploadHandle;
export 'package:fiber_backend_services/src/engine/services/capabilities/storage/cache.dart'
    show CacheCall, CacheClearing, CacheHandle, CacheLevel, CacheLine, CacheLook;
export 'package:fiber_backend_services/src/engine/services/capabilities/storage/cache_locks.dart'
    show ValkeyStoreLocks, isValkeyStorePrefix;
export 'package:fiber_backend_services/src/engine/services/capabilities/storage/table_realtime.dart'
    show
        TableChangeKind,
        TableRealtimeDropped,
        TableRealtimeEvent,
        TableRealtimeHandle,
        TableRealtimeHost,
        TableRealtimeLevel,
        TableRealtimeLine,
        TableRealtimeNothing,
        TableRealtimeRead,
        TableRealtimeSame,
        TableRealtimeSettings,
        TableRealtimeView;
export 'package:fiber_backend_services/src/engine/services/clients/cloud/signed_calls.dart'
    show
        AwsCredentialChainHandle,
        AwsCredentialSet,
        AwsSignedApi,
        CloudConfigurationInvalid,
        CloudConfigurationMissing,
        GoogleMetadataAccount,
        GoogleSignedApi;
export 'package:fiber_backend_services/src/engine/services/clients/http/cloud_http_client.dart'
    show CloudHttpAnswer, CloudHttpClient, CloudHttpFailure, CloudHttpRefused, CloudHttpTimedOut, CloudHttpUnavailable;
export 'package:fiber_backend_services/src/engine/services/clients/postgres/postgres.dart'
    show
        PostgresAnswer,
        PostgresBacklog,
        PostgresChange,
        PostgresEncryption,
        PostgresEndpoint,
        PostgresFollow,
        PostgresFollowLapsed,
        PostgresIndexDropped,
        PostgresInstalled,
        PostgresLease,
        PostgresMigration,
        PostgresMigrationApplying,
        PostgresMigrationChanged,
        PostgresMigrationEvent,
        PostgresMigrationMissing,
        PostgresPoolHandle,
        PostgresReactionEvent,
        PostgresReactionLevel,
        PostgresReactionLine,
        PostgresReactionSession,
        PostgresReactionTable,
        PostgresReactions,
        PostgresRow,
        PostgresRowOperation,
        PostgresServerError,
        PostgresSetting,
        PostgresTarget,
        PostgresTransaction,
        PostgresTypes,
        PostgresUnavailable,
        PostgresUndecoded,
        isPostgresAuthority;
export 'package:fiber_backend_services/src/engine/services/clients/valkey/pubsub/valkey_subscriber.dart'
    show ValkeySubscriber;
export 'package:fiber_backend_services/src/engine/services/clients/valkey/valkey_client.dart'
    show ValkeyClient, valkeyCommandSlot, valkeyKeySlot, valkeySlotCount;
export 'package:fiber_backend_services/src/engine/services/clients/valkey/valkey_exception.dart'
    show ValkeyCommandFailure, ValkeyException, ValkeyUnavailable;
export 'package:fiber_backend_services/src/engine/services/clients/valkey/valkey_url.dart'
    show ValkeyNode, ValkeyTopology, ValkeyUrl;
export 'package:fiber_backend_services/src/engine/services/http/admission.dart'
    show
        AdmissionOutcome,
        AdmissionPass,
        AdmissionRefused,
        AdmissionRethrow,
        AdmissionStage,
        AdmissionUnauthenticated,
        AdmissionVerify,
        AdmittedCaller,
        UnprovenQuotaStep,
        admit,
        unprovenQuota;
export 'package:fiber_backend_services/src/engine/services/http/health.dart'
    show followDatabaseHealth, followValkeyHealth;
export 'package:fiber_backend_services/src/engine/services/http/idempotency.dart'
    show
        IdempotencyClaim,
        IdempotencyConflict,
        IdempotencyEntry,
        IdempotencyHandling,
        IdempotencyInvalid,
        IdempotencyKeyed,
        IdempotencyKeys,
        IdempotencyOpening,
        IdempotencyOtherBody,
        IdempotencyReplay,
        IdempotencyReplayed,
        IdempotencyRun,
        IdempotencyTaken,
        IdempotencyUnkeyed;
export 'package:fiber_backend_services/src/engine/services/http/rate_counter.dart'
    show
        CountedRule,
        RateCount,
        RateCountAllowed,
        RateCountLimited,
        RateCountUnavailable,
        RateCounter,
        RateEvent,
        RateOutage,
        RateRecovered;
export 'package:fiber_backend_services/src/engine/services/http/rate_limit.dart'
    show ValkeyRateLimits, ValkeyRateVerdict;
export 'package:fiber_backend_services/src/engine/services/http/webhook_deliveries.dart'
    show WebhookDeliveries, WebhookDeliveryClaim;
export 'package:fiber_backend_services/src/engine/wire.dart' show HeaderField;
