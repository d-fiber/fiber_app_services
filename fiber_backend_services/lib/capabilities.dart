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

/// What a scribe server can do beyond answering a request, one capability
/// each: the tables of Postgres, the mail, the SMS, the queues, the crons,
/// the shared cache, the stored files, the realtime families and the
/// accounts.
///
/// A project declares what it uses in its `scribe.xml`, which alchemy
/// edits: a table, an email, an SMS, a queue, a cron, a cache, a folder of
/// files, a realtime family or a role of the accounts, each with its
/// settings, the functions of `lib/` that hold code naming them. The
/// generator of `scribe_cli` writes, in the project's `lib/gen/`, one class
/// per capability with a static member per declaration, built from the
/// builder of its capability (`SmtpClientBuilder`, `SmsClientBuilder`,
/// `QueueClientBuilder`, `CronClientBuilder`, `CacheClientBuilder`,
/// `BucketClientBuilder`, `RealtimeClientBuilder`, `AuthClientBuilder`) and
/// typed as the client the builder extends (`SmtpClient`, `SmsClient`,
/// `QueueClient`, `CronClient`, `CacheClient`, `BucketClient`,
/// `RealtimeClient`, `AuthClient`); a table becomes a member of `Database`. A builder carries the settings and a client what the
/// code calls at run time, so a route that tried to change a setting would
/// not compile. The project reaches each declaration by the short name of
/// its capability. The classes of this library that end with `Capability`
/// hold what every declaration of a capability shares: its setup, its
/// closing, its fakes for tests, and the members a route calls, which the
/// generated classes forward.

/// An SMS sender or an object store written in a project tells a failure
/// that passes from one that will not by the exception it throws: a
/// `CloudUnavailable` when the provider cannot serve now, which the SMS queue
/// tries again, and a `CloudRefusal` when it refused the call itself, which
/// the SMS queue logs and drops.
///
/// ```dart
/// await Queue.welcomeEmails.push(WelcomeEmail(accountId: id));
/// await Auth.user.signIn.password(email: email, password: password, device: device);
/// ```
library;

export 'package:fiber_backend_services/src/sms/address/phone_number.dart' show normalizePhone;
export 'package:fiber_backend_services/src/sms/message/sms_message.dart' show SmsMessage;
export 'package:fiber_backend_services/src/sms/sms_capability.dart' show SmsCapability;
export 'package:fiber_backend_services/src/sms/sms_client.dart' show SmsClient, SmsClientBuilder;
export 'package:fiber_backend_services/src/sms/transport/sms_sender.dart' show SmsSender, SmsSenderRefused;
export 'package:fiber_backend_services/src/smtp/address/allowed_domains.dart' show AllowedDomains;
export 'package:fiber_backend_services/src/smtp/address/mail_address.dart' show MailAddress;
export 'package:fiber_backend_services/src/smtp/delivery/mail_event.dart' show MailEvent;
export 'package:fiber_backend_services/src/smtp/drivers/smtp_mailer.dart' show SmtpMailer;
export 'package:fiber_backend_services/src/smtp/message/email.dart' show Email;
export 'package:fiber_backend_services/src/smtp/message/mail_attachment.dart' show BytesAttachment, MailAttachment;
export 'package:fiber_backend_services/src/smtp/message/mail_language.g.dart' show MailLanguage;
export 'package:fiber_backend_services/src/smtp/message/mail_tag.dart' show MailTag;
export 'package:fiber_backend_services/src/smtp/smtp_capability.dart' show SmtpCapability;
export 'package:fiber_backend_services/src/smtp/smtp_client.dart' show SmtpClient, SmtpClientBuilder;
export 'package:fiber_backend_services/src/smtp/suppression/suppression_list.dart' show SuppressionList;
export 'package:fiber_backend_services/src/smtp/transport/mail_url.dart' show MailUrl, SmtpCredentials, SmtpSecurity;
export 'package:fiber_backend_services/src/smtp/transport/mailer.dart'
    show MailException, MailRefused, MailUnavailable, Mailer;
export 'package:fiber_backend_services/src/cron/cron_capability.dart' show CronCapability;
export 'package:fiber_backend_services/src/cron/cron_client.dart' show CronClient, CronClientBuilder;
export 'package:fiber_backend_services/src/cron/cron_event.dart' show CronEvent, CronSkip;
export 'package:fiber_backend_services/src/cron/run/cron_run.dart' show CronRun;
export 'package:fiber_backend_services/src/cron/run/cron_status.dart' show CronStatus;
export 'package:fiber_backend_services/src/cron/schedule/month_day.dart' show MonthDay;
export 'package:fiber_backend_services/src/cron/schedule/schedule.dart' show Calendar, Every, Schedule;
export 'package:fiber_backend_services/src/cron/schedule/time_of_day.dart' show TimeOfDay;
export 'package:fiber_backend_services/src/cron/schedule/time_zone.g.dart' show TimeZone;
export 'package:fiber_backend_services/src/cron/schedule/weekday.dart' show Weekday;
export 'package:fiber_backend_services/src/cron/scheduler/scheduler.dart' show CronKey, Scheduler;
export 'package:fiber_backend_services/src/cron/state/cron_state.dart' show CronState;
export 'package:fiber_backend_services/src/queue/addressing/queue_url.dart'
    show PubSubQueueUrl, QueueUrl, SqsQueueUrl, ValkeyQueueUrl;
export 'package:fiber_backend_services/src/queue/brokers/broker.dart' show Broker, ReceivedMessage;
export 'package:fiber_backend_services/src/queue/brokers/pubsub_broker.dart' show PubSubBroker;
export 'package:fiber_backend_services/src/queue/brokers/sqs_broker.dart' show SqsBroker;
export 'package:fiber_backend_services/src/queue/dead/dead_letters.dart' show DeadJob, DeadLetterJobs, DeadLetters;
export 'package:fiber_backend_services/src/queue/declaration/job_retry.dart' show RetryWait;
export 'package:fiber_backend_services/src/queue/job/job_id.dart' show JobId;
export 'package:fiber_backend_services/src/queue/job/job_interruption.dart'
    show JobDiscarded, JobInterruption, JobSnoozed;
export 'package:fiber_backend_services/src/queue/job/queue_message.dart' show QueueMessage;
export 'package:fiber_backend_services/src/queue/queue_capability.dart' show QueueCapability;
export 'package:fiber_backend_services/src/queue/queue_client.dart' show QueueClient, QueueClientBuilder, QueueJobs;
export 'package:fiber_backend_services/src/rate_limit/rate_bucket.dart' show RateBucket;
export 'package:fiber_backend_services/src/rate_limit/rate_decision.dart' show Allowed, Limited, RateDecision;
export 'package:fiber_backend_services/src/rate_limit/rate_limit.dart' show RateLimit;
export 'package:fiber_backend_services/src/rate_limit/rate_limiter.dart'
    show RateLimiter, RateLimiterPort, RateRefundPort;
export 'package:fiber_backend_services/src/realtime/realtime_capability.dart' show RealtimeCapability;
export 'package:fiber_backend_services/src/realtime/realtime_client.dart' show RealtimeClient, RealtimeClientBuilder;
export 'package:fiber_backend_services/src/auth/account/account_event.dart' show AccountEvent;
export 'package:fiber_backend_services/src/auth/account/admission.dart' show Admission, Admitted, NotAdmitted;
export 'package:fiber_backend_services/src/auth/account/change/account_change.dart'
    show
        AccountChange,
        ChangeRefusal,
        ChangeRefused,
        Changed,
        CodeSent,
        PasskeyCreation,
        RecoveryCodesIssued,
        TotpStarted;
export 'package:fiber_backend_services/src/auth/account/change/account_changes.dart' show AccountChanges;
export 'package:fiber_backend_services/src/auth/auth_capability.dart' show AuthCapability;
export 'package:fiber_backend_services/src/auth/auth_client.dart' show AuthClient, AuthClientBuilder;
export 'package:fiber_backend_services/src/auth/auth_settings.dart' show AuthSettings;
export 'package:fiber_backend_services/src/auth/credential/mfa/role_mfa.dart' show RoleMfa;
export 'package:fiber_backend_services/src/auth/credential/passkey/role_passkeys.dart' show RolePasskeys;
export 'package:fiber_backend_services/src/auth/credential/password/password_hasher.dart' show PasswordHasher;
export 'package:fiber_backend_services/src/auth/credential/password/passwords.dart' show Passwords;
export 'package:fiber_backend_services/src/auth/credential/provider/apple/apple_signing.dart' show AppleSigning;
export 'package:fiber_backend_services/src/auth/credential/provider/open_id_settings.dart' show OpenIdSettings;
export 'package:fiber_backend_services/src/auth/crypto/key/es256_key.dart' show Es256PrivateKey;
export 'package:fiber_backend_services/src/auth/device/device_proof.dart' show DeviceProof;
export 'package:fiber_backend_services/src/auth/device/role_devices.dart' show RoleDevices;
export 'package:fiber_backend_services/src/auth/message/mail/auth_mail.dart' show AuthMail;
export 'package:fiber_backend_services/src/auth/message/mail/auth_notice.dart' show AuthNotice, AuthNoticeKind;
export 'package:fiber_backend_services/src/auth/message/sms/auth_sms.dart' show AuthSms;
export 'package:fiber_backend_services/src/auth/session/reauthentication.dart' show Reauthentication;
export 'package:fiber_backend_services/src/auth/session/role_sessions.dart' show RoleSessions;
export 'package:fiber_backend_services/src/auth/session/token/session_tokens.dart' show SessionTokens;
export 'package:fiber_backend_services/src/auth/sign_in/sign_in.dart' show SignIn;
export 'package:fiber_backend_services/src/auth/sign_in/sign_in_result.dart'
    show
        ChallengeRequired,
        MfaEnrollmentRequired,
        MfaRequired,
        NonceIssued,
        PasskeyChallenge,
        SignInRefusal,
        SignInRefused,
        SignInResult,
        SignedIn;
export 'package:fiber_backend_services/src/auth/sign_up/sign_up.dart' show SignUp;
export 'package:fiber_backend_services/src/auth/tables/gen/database.dart'
    show Account, AccountId, Device, DeviceId, Passkey, PasskeyId, Session, SessionId;
export 'package:fiber_backend_services/src/auth/token/token_purpose.dart' show TokenPurpose;
export 'package:fiber_backend_services/src/realtime/presence.dart' show Presence;
export 'package:fiber_backend_services/src/realtime/realtime_event.dart' show RealtimeEvent;
export 'package:fiber_backend_services/src/realtime/topic.dart' show Topic;
export 'package:fiber_backend_services/src/support/same_secret.dart' show sameSecret;
export 'package:fiber_backend_services/src/bucket/bucket_capability.dart' show BucketCapability;
export 'package:fiber_backend_services/src/bucket/bucket_client.dart'
    show BucketClient, BucketClientBuilder, BucketKey, BucketKeys;
export 'package:fiber_backend_services/src/bucket/bucket_url.dart' show BucketUrl, GcsBucketUrl, S3BucketUrl;
export 'package:fiber_backend_services/src/bucket/content/file_type.dart' show FileFamily, FileType;
export 'package:fiber_backend_services/src/bucket/declaration/key_template.dart' show KeyTemplate;
export 'package:fiber_backend_services/src/bucket/drivers/gcs_object_store.dart' show GcsObjectStore;
export 'package:fiber_backend_services/src/bucket/drivers/s3_object_store.dart' show S3ObjectStore;
export 'package:fiber_backend_services/src/bucket/index/stored_object.dart' show ObjectKey, StoredObject;
export 'package:fiber_backend_services/src/bucket/object_store.dart'
    show ObjectEntries, ObjectEntry, ObjectStore, ResumableObjectStore;
export 'package:fiber_backend_services/src/bucket/reconciliation.dart' show Reconciliation;
export 'package:fiber_backend_services/src/bucket/upload_result.dart'
    show Stored, TooLarge, UploadRejected, UploadResult;
export 'package:fiber_backend_services/src/bucket/visibility.dart' show Visibility;
export 'package:fiber_backend_services/src/cache/cache_capability.dart' show CacheCapability;
export 'package:fiber_backend_services/src/cache/cache_client.dart' show CacheClient, CacheClientBuilder;
export 'package:fiber_backend_services/src/cache/cache_store.dart'
    show CacheEntries, CacheEntry, CacheStore, CacheWrite, CacheWrites;
export 'package:fiber_backend_services/src/cache/distributed_lock.dart' show DistributedLock;
export 'package:fiber_backend_services/src/database/tables.dart';
export 'package:fiber_backend_services/src/clients/cloud/http/cloud_exception.dart'
    show CloudException, CloudRefusal, CloudUnavailable;
