# Changelog

## Unreleased

One major: the package is laid out by capability, imports itself with `package:` URIs, and passes
fiber_lint 2.0.2 with no finding, its public API included. The entry points (`backend.dart`,
`capabilities.dart`, `http.dart`, `process.dart`, `registry.dart`, `server.dart`, `testing.dart`,
`types.dart`, `generated.dart`) are unchanged; only `lib/src` moved.

- **Breaking**: `lib/src` is grouped by capability (`auth/`, `bucket/`, `cache/`, `cron/`, `database/`,
  `queue/`, `rate_limit/`, `realtime/`, `sms/`, `smtp/`, `service/`, ...) instead of `capabilities/`,
  `clients/` and `process/`. An import of a `src/` file moves to the new folder; the entry points
  above are the supported way in.
- **Breaking**: a function, method or constructor with two parameters or more takes them by name; one
  with a single parameter takes it by position. A callback type takes positional parameters
  (`ObjectStore` save: `(bytes, contentType, isInline)`, `requestLogger(logger: (message, isError))`).
- **Breaking**: a boolean reads `is` + an affirmative (table below).
- **Breaking**: names that said `open` or put the selection in the operation are renamed (table below).
- **Breaking**: `ServiceImpl`, `ScribeServer`, `RealtimeBus` and `CapabilitiesStartup` expose
  `Observable<bool> isInitialized` (static on `RealtimeBus` and `CapabilitiesStartup`).
- The one-value `_Op` holders of the engine binding are plain constants.

| Before | After |
| --- | --- |
| `SealedBox.open` | `SealedBox.unseal` |
| `openSession` | `startSession` |
| `Sessions.open` | `Sessions.start` |
| `ObjectStore.openUpload` | `ObjectStore.startUpload` |
| `ObjectStore.openResumable` | `ObjectStore.startResumable` |
| `DatabaseUrl.openPool` | `DatabaseUrl.createPool` |
| `ZoneTransaction.open` | `ZoneTransaction.run` |
| `ChangeAnswer.opened` | `ChangeAnswer.passkeyChecked` |
| `passkeyRegistrationOpen` | `checkPasskeyRegistration` |
| `SignInEntry.open` | `SignInEntry.finish` |
| `openFrame` | `startFrame` |
| `JobCipher.open`, `SecretBox.open` | `JobCipher.unseal`, `SecretBox.unseal` |
| `openSealedFile` | `readSealedFile` |
| `openSealedValue` | `readSealedValue` |
| `ObjectStoreHandle.openUpload` | `ObjectStoreHandle.startUpload` |
| `ObjectStoreHandle.openResumable` | `ObjectStoreHandle.startResumable` |
| `IdempotencyKeys.open` | `IdempotencyKeys.check` |
| `webSocketOpening` | `checkWebSocketHandshake` |
| `JobSeal.open` | `JobSeal.unseal` |
| `JobSeal.openJson` | `JobSeal.unsealJson` |
| `StoredState.decodedAll` | `StoredState.decoded` |
| `MemoryObjectStore.readSigned` | `MemoryObjectStore.resolve` |
| `HandlerUse` | `HandlerExtension` |

| Boolean before | After |
| --- | --- |
| `acceptAnyCertificate` | `isAnyCertificateAccepted` |
| `acceptsDelay` | `isDelayAccepted` |
| `accessLog` | `isAccessLogged` |
| `allowed` | `isAllowed` |
| `always` | `isAlways` |
| `answered` | `isAnswered` |
| `anywhere` | `isAnywhere` |
| `asText` | `isText` |
| `audited` | `isAudited` |
| `auth` | `isAuth` |
| `bodyStreams` | `isBodyStreamed` |
| `bodyTaken` | `isBodyTaken` |
| `bounded` | `isBounded` |
| `bucket` | `isBucket` |
| `bySystem` | `isBySystem` |
| `canSendSms` | `isSmsAllowed` |
| `cancelled` | `isCancelled` |
| `carriesBody` | `isBodyCarried` |
| `certificateAuthority` | `isCertificateAuthority` |
| `challengesNewDevices` | `isNewDeviceChallenged` |
| `challengesUnknown` | `isUnseenDeviceChallenged` |
| `clean` | `isClean` |
| `columnKeys` | `isColumnKeys` |
| `complete` | `isComplete` |
| `configured` | `isConfigured` |
| `cors` | `isCors` |
| `create` | `isCreating` |
| `created` | `isCreated` |
| `cron` | `isCron` |
| `descending` | `isDescending` |
| `describe` | `isDescribed` |
| `development` | `isDevelopment` |
| `discard` | `isDiscarded` |
| `dropped` | `isDropped` |
| `durable` | `isDurable` |
| `emailVerified` | `isEmailVerified` |
| `encodePathTwice` | `isPathEncodedTwice` |
| `encrypted` | `isEncrypted` |
| `enforcesAccess` | `isAccessEnforced` |
| `exact` | `isExact` |
| `exists` | `isExisting` |
| `explicitZero` | `isExplicitZero` |
| `exposesPassword` | `isPasswordExposed` |
| `failOpen` | `isFailOpen` |
| `fallback` | `isFallback` |
| `flag` | `isFlag` |
| `followed` | `isFollowed` |
| `fromDelayed` | `isFromDelayed` |
| `fromOutbox` | `isFromOutbox` |
| `fromReplica` | `isFromReplica` |
| `guarded` | `isGuarded` |
| `hasCode` | `isCodePresent` |
| `hasCrons` | `isCronDeclared` |
| `hasMigrations` | `isMigrationDeclared` |
| `hasModels` | `isModelDeclared` |
| `hasMore` | `isMoreAvailable` |
| `hasQueues` | `isQueueDeclared` |
| `hasRoles` | `isRoleDeclared` |
| `holdsNul` | `isNulHeld` |
| `holdsQueue` | `isQueueHeld` |
| `https` | `isHttps` |
| `identified` | `isIdentified` |
| `ignoreCase` | `isCaseIgnored` |
| `inTransaction` | `isInTransaction` |
| `indexed` | `isIndexed` |
| `inline` | `isInline` |
| `json` | `isJson` |
| `keep` | `isKept` |
| `keepsMetadata` | `isMetadataKept` |
| `last` | `isLast` |
| `limiterUnavailable` | `isLimiterDown` |
| `listed` | `isListed` |
| `lowerInclusive` | `isLowerInclusive` |
| `mail` | `isMail` |
| `mails` | `isMailing` |
| `materialized` | `isMaterialized` |
| `more` | `isMore` |
| `notNull` | `isRequired` |
| `opensWebSocket` | `isWebSocketOpened` |
| `overHttp` | `isOverHttp` |
| `overdue` | `isOverdue` |
| `paused` | `isPaused` |
| `perCaller` | `isPerCaller` |
| `poll` | `isPolling` |
| `primary` | `isPrimary` |
| `private` | `isPrivate` |
| `provesDevice` | `isDeviceProven` |
| `queue` | `isQueue` |
| `ran` | `isRun` |
| `reads` | `isReading` |
| `readsWhole` | `isReadWhole` |
| `rejectsBreachedPasswords` | `isBreachedPasswordRejected` |
| `requiresMfa` | `isMfaRequired` |
| `resubscribed` | `isResubscribed` |
| `reusePort` | `isPortReused` |
| `s3` | `isS3` |
| `sameEncoding` | `isSameEncoding` |
| `scoped` | `isScoped` |
| `searchKey` | `isSearchKey` |
| `secret` | `isSecret` |
| `secure` | `isSecure` |
| `securityHeaders` | `isSecurityHeaders` |
| `sends` | `isSending` |
| `serializable` | `isSerializable` |
| `shared` | `isShared` |
| `sharesOneBucket` | `isOneBucketShared` |
| `signedIn` | `isSignedIn` |
| `signsDelivery` | `isDeliverySigned` |
| `signsParts` | `isPartSigned` |
| `simple` | `isSimple` |
| `socket` | `isSocket` |
| `stored` | `isStored` |
| `system` | `isSystem` |
| `taken` | `isTaken` |
| `takesPartsAgain` | `isPartRetaken` |
| `tlsFromStart` | `isTlsFromStart` |
| `tracks` | `isTracking` |
| `transaction` | `isTransaction` |
| `transactionPooler` | `isTransactionPooler` |
| `transactional` | `isTransactional` |
| `trusted` | `isTrusted` |
| `unique` | `isUnique` |
| `unscoped` | `isUnscoped` |
| `unsupportedScheme` | `isForeignScheme` |
| `upgradesWithStartTls` | `isStartTlsUpgraded` |
| `upperInclusive` | `isUpperInclusive` |
| `value` | `isValue` |
| `verdict` | `isVerdict` |
| `verifiesEmailFirst` | `isEmailVerifiedFirst` |
| `warn` | `isWarning` |
| `whole` | `isWhole` |
| `wholeTable` | `isWholeTable` |
| `withDeleted` | `isWithDeleted` |
| `withReplica` | `isWithReplica` |
| `withTimeZone` | `isWithTimeZone` |
| `write` | `isWriting` |
| `written` | `isWritten` |

## 10.0.1

- `TableRealtime.announce` is public API: the generated `TableClient` of a project passes it as its
  `announcer:`, and as an internal member it drew an `invalid_use_of_internal_member` warning in every
  generated `gen/capabilities/database.dart` that has a realtime table.
- The generated test file `test/src/clients/postgres/models/gen/capabilities/database.dart` is the
  output of scribe_cli 3.0.0 again: one `unscoped` member had been reformatted by hand.

## 10.0.0

One major for the naming guide of Fiber: a member reads `root.selector.operation()`, the setup is
`initialize` and the teardown `dispose`, nothing says `watch`, and every capability keeps its
lifecycle in statics. It takes `fiber_observable` 5.0.0 and `engine` 6.0.0 (core 1.41.0), and needs
Dart 3.13. No dependency is held back.

- **Breaking**: the lifecycle of every capability is static. `Valkey`, `Postgres`, `SmsCapability`,
  `SmtpCapability`, `AuthCapability`, `CronCapability`, `QueueCapability`, `BucketCapability`,
  `CacheCapability`, `DatabaseCapability`, `RateLimiter` and `TestDatabase` have `initialize`
  (`initializeWith` where a test passes its own driver), `dispose`, and
  `static Observable<bool> get isInitialized`. `CronCapability.initialize` is now asynchronous.
- **Breaking**: a member read before its setup throws `NotInitializedError` of `fiber_observable`
  (`await <name>.initialize() first`). `BindingError` and `ServicesNotInitializedError` are removed.
- **Breaking**: a service overrides `Future<void> initialize()` instead of `init()`, and the generated
  `Services` says `initialize`, `dispose` and `isInitializingCapabilities`.
- **Breaking**: the rows of a table, the entries of a cache, the objects of a bucket, the jobs of a
  queue and the crons are selected by `key`, `keys`, `all` and `column`, then operated on (table
  below).
- **Breaking**: an object that holds a resource (a handle of the engine, a client, a connection) has
  no public constructor: it is created ready by a static `initialize` (`final x = await
  X.initialize(...)`), and released by `dispose()` on the instance. An input it refuses throws at
  `initialize`, never at its first use. This covers `Scheduler`, `ValkeyBroker`, `SqsBroker`,
  `PubSubBroker`, `S3ObjectStore`, `GcsObjectStore`, `Worker`, `PostgresDelayedJobs`,
  `ValkeyDelayedJobs`, `QueueOutbox`, `CloudClient`, `AwsApi` (and `AwsApi.initializeS3`),
  `AwsCredentialChain`, `GoogleApi`, `GoogleServiceAccount`, the SMS senders (`TwilioSender`,
  `VonageSender`, `BrevoSender`, `OvhSender`, `SnsSender`), `SmtpMailer`, `PresenceBoard`,
  `RealtimeBus`, `AuthRuntime`, `IdTokenVerifier`, `ProviderKeySet`, `AppleTokens` and
  `BreachedPasswords`. `Worker.initialize` takes `broker:` and `delayed:` by name.
  `objectStoreConformity` and `brokerConformity` take a `FutureOr` factory.
- **Breaking**: the setup that builds those objects is asynchronous too: `SmsCapability.initialize`,
  `SmtpCapability.initialize`, `AuthCapability.initialize`, `AuthCapability.dispose` and `reset`,
  `SmsUrl.sender`, `RealtimeCapability.useMemory` and `AuthRuntime.verifier` return a `Future`.
- **Breaking**: `TwilioSender.initialize` throws the new `SmsSenderRefused` (exported with
  `SmsSender`) when it is given both or neither of `from` and `messagingService`, where the
  constructor threw an `ArgumentError`.
- **Breaking**: the teardown of every long-lived object of this package is `dispose`, where it was
  `close`: the interfaces `Mailer`, `SmsSender`, `ObjectStore`, `RealtimeTransport`, `Broker` and
  `DelayedJobs`, their drivers and test doubles (`MemoryMailer`, `MemoryBroker`,
  `MemoryObjectStore`, `MemoryTransport`, `ValkeyTransport`), `Worker`, `QueueOutbox`, `AuthRuntime`,
  `RealtimeBus`, `PresenceBoard`, `DatabaseSession` and `DatabasePool`, `BreachedPasswords`,
  `AppleTokens`, `ProviderKeySet`, `IdTokenVerifier` and the cloud clients. `dispose` returns a
  `Future` wherever it releases something asynchronously, and every such `Future` is awaited.
  `ValkeySubscriber.close` stays: it mirrors the subscription it wraps.
- **Breaking**: `RealtimeBus.current` throws `NotInitializedError` until `await
  RealtimeBus.initialize()`, which `ValkeySetup` now calls after `Valkey.initialize` (and
  `RealtimeBus.disposeCurrent()` before `Valkey.dispose`); a test calls `await
  RealtimeCapability.useMemory()`. It no longer builds a bus over Valkey on its first read.
- **Breaking**: a `TableRealtime` is a declaration that acquires nothing, so the generated top-level
  `final todoRealtime = TableRealtime(...)` keeps its shape. The realtime of each table in the engine
  is state of the process: `ProjectCapabilities` takes the project's `realtimes`, the database setup
  of `Services.initialize()` starts them (`TableRealtime.initialize(realtimes)`) and its teardown lets
  go of them (`TableRealtime.dispose()`), with `TableRealtime.isInitialized`. A change announced or an
  event viewed before throws `NotInitializedError` (`TableRealtime`); a test that announces without
  `Services` awaits `TableRealtime.initialize([...])`. Two realtimes of one name throw a
  `DuplicateDeclarationError`.
- `QueueCapability.fake` and `reset`, `SmtpCapability.fake` and `reset` and `SmsCapability.fake` and
  `reset` are plain test support, no longer `@visibleForTesting`, so a generated testing file calls
  them without an ignore.
- **Breaking**: `Metrics.appended` is a `String? Function()?`: it answers null when there is nothing
  to append, instead of throwing a `StateError` that was caught.
- The log event of a capability that is ready is `initialized` (it was `opened`).
- `CacheClient.key`, the namespace of a cache, is `CacheClient.namespace`.
- Takes `engine` 6.0.0: its handles are initialized and disposed asynchronously
  (`await ValkeyClient.initialize(url)`, `dispose()`), and `CacheHandle` and `ServiceMailbox` are
  statics. Behaviour is the same, except that a presence leave sent right after its join waits for
  the hold of the join (a core fix).
- No `// ignore` directive and no analysis exclude is left; `lib/lints.yaml` no longer excludes
  `build/**` nor turns `close_sinks` off.

| Removed | Replacement |
|---|---|
| `TableClient.find(id)`, `TableSession.find(id)` | `key(id).get()` (also `require()`, `exists()`) |
| `TableClient.rowsWhereIn(pick, values)` / `countsWhereIn` | `column(pick).among(values).get()` / `.counts()` |
| `TableClient.insertAll(values)` | `all.insert(values)` |
| `TableClient.upsert(value)` | `save(value)` |
| `TableClient.upsertAll(values)` | `all.save(values)` |
| `TableClient.updateEach(changes)` | `all.update(changes)` |
| `TableClient.insertMissing(values)` | `all.insertMissing(values)` |
| `TableClient.deleteEach(keys)` | `keys(keys).delete()` |
| `TableClient.importAll(values, batchSize:)` | `all.import(values, batchSize:)` |
| generated `findByX(x)` / `upsertByX(value)` | `x(value).get()` / `x(value.x).save(value)` (`UniqueQuery`) |
| generated `upsertOn(column, value)` | `column(pick).unique(value).save(value)` |
| generated `updateIfUnchanged` / `deleteIfUnchanged` | `updateAtVersion` / `deleteAtVersion` |
| generated `transferOwner` | `transferOwnership` |
| `TableClient(watcher:)`, `TableReactions.watch(watcher)` | `TableClient(announcer:)`, `follow(follower)` |
| `CacheClient.get(id)` / `set(id, value)` / `delete(id)` | `key(id).get()` / `key(id).save(value)` / `key(id).delete()` |
| `CacheClient.upsert(id, compute)` | `key(id).getOrSave(compute)` |
| `CacheClient.getMany(ids)` / `deleteMany(ids)` | `keys(ids).get()` / `keys(ids).delete()` |
| `CacheClient.setMany(values)` / `clear()` | `all.save(values)` / `all.delete()` |
| `CacheClient.key` (the namespace) | `CacheClient.namespace` |
| `CacheStore.get` / `set` / `delete` / `getMany` / `setMany` | `key(k).get()` / `key(k).save(v, ttl:)` / `keys(ks).delete()` / `keys(ks).get()` / `all.save(entries)` |
| `ObjectStore.put` / `get` / `remove` | `key(k, visibility:).save(bytes, ...)` / `key(k, visibility:).get()` / `keys(ks, visibility:).delete()` |
| `CheckedObjectStore.getAtMost` / `ResumableObjectStore.getRange` | `key(k, visibility:).get(maxBytes:)` / `get(start:, end:)` |
| `BucketClient.find(arguments)` / `removeAll(arguments)` | `key(arguments).get()` / `keys(arguments).delete()` |
| `QueueClient.pushAll(jobs, delay:)` | `all.push(jobs, delay:)` |
| `DeadLetters.retryAll()` | `all.retry()` |
| `CronCapability.find(name)`, `Scheduler.find(name)` | `key(name).get()` |
| `Scheduler(crons)`, `Scheduler.observing(...)` | `await Scheduler.initialize(crons)`, `await Scheduler.initializeObserving(...)` |
| `StateStore.read(names)` | `keys(names).get()` |
| `PendingUploads.find(token, ...)` | `key(token).require(path:, account:)` |
| `RealtimeBus.listen` | `RealtimeBus.events` |
| `ValkeyBroker(url)`, `S3ObjectStore(url)`, `GcsObjectStore(url)` | `await ValkeyBroker.initialize(url)`, `await S3ObjectStore.initialize(url)`, `await GcsObjectStore.initialize(url)` |
| `SqsBroker(url, ...)`, `PubSubBroker(url, ...)` | `await SqsBroker.initialize(url, ...)`, `await PubSubBroker.initialize(url, ...)` |
| `Worker(queue, broker, delayed)` | `await Worker.initialize(queue, broker:, delayed:)` |
| `PostgresDelayedJobs(broker)`, `ValkeyDelayedJobs(valkey, broker, keys)` | `await PostgresDelayedJobs.initialize(broker)`, `await ValkeyDelayedJobs.initialize(valkey, broker:, keys:)` |
| `QueueOutbox(departure, turnTimeout:)` | `await QueueOutbox.initialize(departure, turnTimeout:)` |
| `CloudClient(...)` | `await CloudClient.initialize(...)` |
| `AwsApi(...)`, `AwsApi.s3(...)`, `AwsCredentialChain(...)` | `await AwsApi.initialize(...)`, `await AwsApi.initializeS3(...)`, `await AwsCredentialChain.initialize(...)` |
| `GoogleApi(...)`, `GoogleServiceAccount(...)` | `await GoogleApi.initialize(...)`, `await GoogleServiceAccount.initialize(...)` |
| `TwilioSender(...)`, `VonageSender(...)`, `BrevoSender(...)`, `OvhSender(...)`, `SnsSender(...)` | `await <Sender>.initialize(...)` |
| the `ArgumentError` of `TwilioSender` | `SmsSenderRefused` thrown by `TwilioSender.initialize` |
| `SmtpMailer(url, ...)` | `await SmtpMailer.initialize(url, ...)` |
| `PresenceBoard(transport)` | `await PresenceBoard.initialize(transport)` |
| `RealtimeBus.memory()`, `RealtimeBus.over(valkey)`, `RealtimeBus.through(connect)` | `await RealtimeBus.initializeMemory()`, `await RealtimeBus.initializeOver(valkey)`, `await RealtimeBus.initializeThrough(connect)` |
| `RealtimeBus.current` built on its first read | `await RealtimeBus.initialize()` (called by `ValkeySetup`) |
| `RealtimeBus.closeCurrent()` | `RealtimeBus.disposeCurrent()` |
| the realtime of a table started at its first use | `TableRealtime.initialize(realtimes)` / `TableRealtime.dispose()`, run by `Services` from `ProjectCapabilities(realtimes:)` |
| `AuthRuntime(settings, ...)` | `await AuthRuntime.initialize(settings, ...)` |
| `IdTokenVerifier(provider, ...)`, `ProviderKeySet(provider, ...)` | `await IdTokenVerifier.initialize(provider, ...)`, `await ProviderKeySet.initialize(provider, ...)` |
| `AppleTokens(signing, tokenSecret, ...)` | `await AppleTokens.initialize(signing, tokenSecret:, ...)` |
| `BreachedPasswords(...)` | `await BreachedPasswords.initialize(...)` |
| `close()` of `Mailer`, `SmsSender`, `ObjectStore`, `RealtimeTransport`, `Broker`, `DelayedJobs`, their drivers and doubles, `Worker`, `QueueOutbox`, `AuthRuntime`, `RealtimeBus`, `PresenceBoard`, `DatabaseSession`, `DatabasePool`, `BreachedPasswords`, `AppleTokens`, `ProviderKeySet`, `IdTokenVerifier`, `CloudClient`, `AwsApi`, `AwsCredentialChain`, `GoogleApi`, `GoogleServiceAccount` | `dispose()` |
| synchronous `SmsCapability.initialize`, `SmtpCapability.initialize`, `AuthCapability.initialize`, `SmsUrl.sender`, `RealtimeCapability.useMemory` | the same names, awaited |
| `ObjectStore Function()` / `Broker Function()` of the conformity suites | `FutureOr<ObjectStore> Function()` / `FutureOr<Broker> Function()` |
| `Valkey.open`, `Postgres.open`, `XCapability.open`, `RateLimiter.open` | `initialize` |
| `SmsCapability.openWith`, `SmtpCapability.openWith`, `QueueCapability.openWith`, `BucketCapability.openWith` | `initializeWith` (as asynchronous as before) |
| `Valkey.close`, `Postgres.close`, `XCapability.close` | `dispose` |
| `ServiceImpl.init`, `ServiceInit` | `ServiceImpl.initialize`, `ServiceInitialize` |
| `ServiceSlot.start(init:)` | `ServiceSlot.start(initialize:)` |
| `Services.close()` | `Services.dispose()` |
| `ServicesStartup.close` / `closeCurrent` | `ServicesStartup.dispose` / `disposeCurrent` |
| `Services.initialize(isOpeningCapabilities:)` | `Services.initialize(isInitializingCapabilities:)` |
| `startServicesForTest(close:)` | `startServicesForTest(dispose:)` |
| `OpenPools` | `InitializedPools` |
| `CapabilityOpening`, `*Opening` | `CapabilitySetup`, `*Setup` |
| `Capability.open` / `Capability.close` | `Capability.initialize` / `Capability.dispose` |
| `Environment.isOpen` | `Environment.isCurrentSet` |
| `BindingError`, `ServicesNotInitializedError` | `NotInitializedError` |
| `Metrics.appended` throwing `StateError` | `Metrics.appended` answering null |

## 9.0.0

- **Breaking**: takes `engine` 5.0.0 (core 1.40.0, contract 4.0.0). It fixes the readings of
  Postgres values this package kept until now:
  - a year before the era, `0044-03-15 BC`, is read as its proleptic year (1 BC is the year 0), in a
    `timestamptz`, a `timestamp`, a `date` and their ranges, where it was refused;
  - an offset with seconds, the local mean time Postgres writes before a zone took its standard time
    (`+00:09:21`), and a `timetz` such as `12:00:00+05:30:15`, move the value to the second, where
    they were refused;
  - `pgDecodeInterval` reads every `IntervalStyle`: `postgres` (`-1 days +00:00:01` was refused for
    its `+`), `sql_standard`, `postgres_verbose` and `iso_8601`;
  - `infinity` and `-infinity` throw `infinity is not a DateTime` or `infinity is not a Duration`,
    rather than `Invalid date format` or `Not an interval`;
  - an interval in years throws `An interval in years has no fixed length`, one in months
    `An interval in months has no fixed length`: neither has a fixed length, and no convention of 30
    or 365.25 days is applied.
- The time zones of the engine are those of IANA 2026f: Cuba stays on UTC-4 from 2026-11-01 to
  2027-03-14. The test that compares the zones with the `timezone` package skips those months for
  `America/Havana` until that package has 2026f.
- `SignIn.emailCode` (and `sendCode` by email) while no email can be sent answers
  `SignInRefusal.mailUnavailable` at once, before any limiter counts it and before any code is issued,
  as a sign-up that proves the email first does since 8.0.0, rather than issuing the code and throwing a
  `StateError` when it is sent.
- `SignIn.phoneCode` (and `sendCode` by SMS) while no SMS can be sent answers the new
  `SignInRefusal.smsUnavailable` the same way, before any limiter and before any code is issued,
  rather than throwing a `StateError`. A `switch` over `SignInRefusal` needs the new case.
- `StateStore.endedJson` is replaced by `StateStore.endedTexts`, which gives the JSON of the try and
  the instant of its success in one value; `StateStore.decoded` is replaced by `StateStore.decodedAll`,
  which reads the states of several crons in one call from `KeptState` values. A state that cannot be
  read is still logged as `state not read` and read as empty, its error now a `FormatException` with
  the reason the engine gives.
- `CacheStateStore.keep` and `pauseFor`, and `stagingPrefix`, are no longer constants: they are read
  from the engine, with the same values.
- `FileType.contentType`, `extensions`, `family` and `isShownInline` are getters over the table of
  the engine, read once, rather than fields of the enum, with the same values.
- The engine decides a reconciliation and a removal of orphans, in one call per step, with the same
  answers.
- The engine writes the state of a cron try that ended (its JSON, its instants as before) and reads it
  back, a batch in one call (reading 50 states is about 42% faster), and gives the statements of
  `__cron_state__`, the words logged for a skipped occurrence and the statements of the list of
  suppressed addresses.
- Left in Dart because each check costs less there than one call of the engine: the admission of an
  upload and `FileType.forName` (over the extensions the engine declares), `StateStore.startedJson`,
  `CloudResponse.ensureSuccess`, the validations of an `Email`, `MailLanguage.fromTag`, the bounds of `PageRequest` and `CursorRequest`, the replay ring of
  the transport in memory and the assembly of the rows of a relation.

## 8.2.0

- Takes `engine` 4.2.0. `sealedVariables` reads the sealed file through the engine (`openSealedFile`): the
  JSON, its shape, the environment and its key, and the opening of each value. The values and errors are
  the same as before. The variables, the migrations folder and the text of the differences stay in Dart,
  where they are faster than a call.

## 8.1.0

- Takes `engine` 4.1.0. The values of a row are read by the engine, one call per value: `timestamptz`,
  `timestamp`, `date`, `time`, `interval`, `bytea` and the `daterange`, `tsrange` and `tstzrange`
  ranges, and `MacAddress.parse`; `pgEncodeBytea` writes through it too. Reading a row of these types
  is about 44% faster. `point`, integer and numeric ranges, floats, `numeric`, `inet` and `cidr`, and
  every other encode stay in Dart, where they are faster than a call.
- The engine writes the statements of upkeep: the purge of expired rows and of the history, the read
  of the history of a row, `estimatedRows` and the refresh of a materialized view; `SqlIdentifier.quote`
  quotes through it, and the encryption of a database address comes from its `sslmode` as the engine
  reads it.
- The public API and the behaviour are unchanged, refusals included.

## 8.0.0

Takes `engine` 4.0.0, which fixes old rules the move to Rust kept as they were. Public answers change:

- A sign-in through an OpenID Connect provider whose discovery document is not UTF-8 JSON answers
  `SignInRefusal.providerUnavailable` and logs `identity provider discovery refused` with its reason,
  like any unusable document, rather than throwing a `FormatException`.
- `SignUp.password` in a role that calls `requireVerifiedEmail`, while no email can be sent, answers
  the new `SignInRefusal.mailUnavailable` before any limiter, rather than throwing a `StateError` once
  the password was hashed. A `switch` over `SignInRefusal` needs the new case.
- An address the mail cannot carry, such as `ada@example.com.` or `ada@exämple.com`, is refused with
  `invalidInput` by a sign-up, a sign-in by code and a change of email, and a reset request for it sends
  nothing, rather than failing with an `ArgumentError` when the mail is built. A sign-in by password
  still reads such an address, so an account that holds one keeps signing in.
- `DeadLetters.retryAll` and `purge` stop at the first job they already handled, as they said: the new
  jobs after it in the same batch are left for the next call instead of being handled.
- A provider's keys served with a `max-age` past 64 bits are kept a day, the longest bound, not an hour.
  The algorithms a discovery document announces apply once its keys are kept: a key fetch that fails
  leaves the algorithms of the keys still held.
- An SMS refused for good leaves no `sms:sent:<id>` mark, so the same message pushed again is sent. A
  cache store that throws an `Error` while the mark is read or written is logged and the message sent,
  as one that throws an `Exception` already was, rather than failing the job. The reason of a mark that
  cannot be read or written is masked in the log, as the words of a provider are. The length of a text
  still counts UTF-16 code units, as a provider bills a Unicode text; `SmsMessage.maxLength` says so.
- A blank `SESSION_SECRET` or `TOKEN_SECRET` is still reported as required, as every blank variable is
  unset; a test now says so, and so does `AuthSettings.from`.

## 7.1.3

- Tests only. The test of the presence board that renews every topic at once waits for the three
  holds with a bound of five seconds rather than a fixed number of turns of the event loop; a
  renewal goes through the mailbox of the engine, whose answers come back as port messages, and a
  loaded runner saw none of them yet. The test of a message with copies looks for a `Bcc` header
  line rather than the letters `bcc`, which a random `Message-ID` can hold. Nothing changes for a
  project.

## 7.1.2

- Takes `engine` 3.2.0, which adds the conditional read of a body to the kit, so that
  `fiber_scribe_backend` takes it beside this package. Nothing changes for a project.

## 7.1.1

- An SMS is delivered by the rules of engine v3.1.0: the number held back outside `SMS_ALLOW`,
  the marker `sms:sent:<id>` that keeps a retried message from reaching its number twice, what
  each answer of the provider leaves behind and the lines of the log, the numbers masked, are
  decided by the engine, read once, with one call per message as before. `SmsMessage` checks its
  number and the length of its text, and `SmsCapability.open` and the opening the prefixes of
  `SMS_ALLOW`, by the engine too. The public API and the behaviour are unchanged.

## 7.1.0

- `TraceContext.of` wraps the `TraceSpan` the engine opened for a request it received: engine
  v3.0.0 continues the `traceparent` behind trusted proxies, or starts a trace, before the request
  reaches Dart. `TraceContext.continuing` and `TraceContext.start` stay for a request built in
  memory.
- Takes `fiber_observable` 3.0.4.

## 7.0.3

- Tests only: the reconciliation tests on the Cloud Storage emulator no longer depend on the clock
  of the container agreeing with the clock of the test to the millisecond; a store whose clock runs
  ahead, as in a Docker VM, made every object look newer than a cutoff of no grace. Nothing changes
  for a project.

## 7.0.2

- The jobs of a push outside a transaction leave by the plan of engine v2.2.0, decided in one call
  that answers at once, by the rules of the relay of the outbox: the lock of a unique job, then
  the broker, the delayed jobs of Postgres or the sorted set of Valkey; the server only does the
  I/O. The statements of the delayed jobs and of the outbox, the key of a gate, the end of a drain,
  the count of dead jobs a call takes and which dead jobs a sweep handles come from the engine, as
  do the commands and the Lua scripts of the locks of `ValkeyCacheStore`, now sent by their digest.
  Rows, keys, lines and errors are unchanged.
- A job whose body is no envelope, on a queue with a gate or pushed with a delay, is now refused
  before anything leaves, where 7.0.0 refused it at the park, after its lock was taken; `push`
  always writes an envelope, so no call of the public API reaches it.

## 7.0.1

- The sign-up by password runs in the `SignIn` machine of engine v2.1.0, as the sign-ins do: the
  order of its checks (the form, the limiters of the caller then of the address, the admission, a
  leaked password, the hash, then the proof of the email first or the creation) and its outcomes are
  decided by the engine; the server only does what each step says. Answers, limiters, rows, emails
  and notices are unchanged.
- How a device stands (trusted, unknown, impersonated) and the token of a new trust come from the
  engine, as do the keys and the buckets of the limiters of `auth`, the page and the `#token=`
  fragment of its links, and the length of its secrets.
- `Contact.outdatedByChange`, which nothing read, is gone.

## 7.0.0

- Breaking: no public type is a record any more; each is a small named class (`engine-v2.0.0`).
  - The realtime transport takes a `TransportListener(onMessage:, onPresence:, onGap:)` and
    answers `KeptEvents(events, isComplete:)`; `complete` is now `isComplete`.
  - `MailUrl.credentials` answers `SmtpCredentials(user, password:)`.
  - `CacheStore.setMany` and `releaseAfter` take a `CacheWrite(key, value:, ttl:)`.
  - The settings of a transaction (`RowScope.settings`, `DatabaseUrl.localSettings`,
    `LocalSettings`, `ZoneTransaction`) are `PostgresSetting`s; `OpenPools.forRead` answers a
    `ReadPool`.
  - `exportOwner` streams `ExportedRow(table, row:)`.
  - `updateEach` takes `KeyedUpdate(key, values:)`.
  - A query that includes relations answers `Included1`, `Included2` or `Included3`, read
    through `row`, `first`, `second` and `third`, in place of positional records.
  - In `auth`: `IssuedCode`, `PasskeyDomain`, `BucketLimit`, `ReachedContact` and
    `DeviceTrust` replace the records of the codes, the passkey domain, the limits, the
    contacts and the trusted devices.
  - The generated tables name `IndexColumn`, `CompositeField`, `ExclusionSchema` and
    `ExpirySchema`, and a key of several columns is a class such as `FavoriteKey` with `==`.
- The internal records and every `.indexed` are gone as well.

## 6.2.2

- The keys of the identity providers are kept by the `KeyCache` of engine v1.30.0: when they are
  fetched again, how long they hold, the fetch shared by the sign-ins that need it, the minute after
  a failed fetch and the discovery document of an OpenID Connect provider are decided by the engine;
  the server only fetches over HTTP. The client secret of Apple and the subject of the identity token
  Apple returns with a refresh token come from the engine too, as do the variables, the issuer rules
  and the constants of Google, Apple and OpenID Connect providers. Nothing public changes and every
  answer stays the same, including a `max-age` past 64 bits read as an hour.

## 6.2.1

- The start of an authenticator app answers a small class of its secret and address instead of a
  record, inside `auth`. Nothing public changes.

## 6.2.0

- Changing the email or the phone of an account, deleting an account (by its owner or by
  `AuthCapability.deleteAccount`), proving an email (`requestEmailVerification`, `verifyEmail`),
  moving an account to another role, banning it, and the options, registration and removal of a
  passkey run in the order the engine decides (`engine-v1.29.0`): the caller and its session, the
  account, a recent session, the limiters, the holder of an address, the code, link or challenge
  spent, the rows written, the sessions closed, the tokens ended, the notice and the callback. The
  answers, the refusals and the rows do not change. Whether a ban still holds comes from the
  engine; the checks of the caller are the engine's for every change, so `callerAccount` is gone.
- Behaviour change: once an email or a phone is replaced, or a passkey added or removed, a notice
  that cannot be sent is written to the journal (`notice not sent`, with the kind and the
  account) and the change answers its success, as 6.1.0 does for the passwords and the
  authenticator app. Before, the error of the mail reached the caller although the change was
  made.

## 6.1.0

- Changing, setting and resetting a password, requesting a reset and reauthenticating a session
  (by password or by a code) run in the order the engine decides (`engine-v1.28.0`): the caller
  and its session, the account, a recent session, the limiters and their buckets, the current
  password (checked against a decoy when a reauthentication meets an account without one), the
  leaked passwords, the link or the code spent, the account claimed by a reset when its email was
  never proven, the sessions closed, the tokens ended, the notice and the callback. The answers,
  the refusals and the rows do not change, and a request of a reset still answers the same whether
  the address holds an account or not. The rule of the length of a password (8 to 128 UTF-16 code
  units), whether a session is recent, and the first secret of a session with its refresh token
  come from the engine; the secret is drawn from the randomness of the system by the engine.
- Behaviour change: once a change of an account is written (a password changed, set or reset, an
  authenticator app confirmed or removed), a notice that cannot be sent is written to the journal
  (`notice not sent`, with the kind and the account) and the change answers its success. Before,
  the error of the mail reached the caller although the change was made.

## 6.0.2

- The authenticator apps and the recovery codes run on the engine (`engine-v1.27.0`): the secret
  of an app and the recovery codes are drawn from the randomness of the system by the engine,
  which seals the secret, writes its address, judges a code (its state, its window and the replay
  guard) and reads and hashes a recovery code as typed. Starting, confirming and removing an app
  and making new recovery codes run in the order the engine decides: the caller and its session,
  the account, a recent session, the limiter of the second factors and the app. The answers, the
  refusals, the notices and the rows do not change, and the number of recovery codes (10) comes
  from the engine (`mfa.recovery_codes`).

## 6.0.1

- The sign-in by passkey and its options run in the order the engine decides (`engine-v1.26.0`):
  the caller's limiter, the reading of the answer, the challenge, its spending, the passkey, the
  account, the user handle, the signature and the counter. The reading of the answer, the
  options, the checks of a new passkey, the domain and origins of `PASSKEY_RP_ID` and
  `PASSKEY_ORIGINS`, and the cap of 20 passkeys per account (`passkeys.per_account`) come from the
  engine too. The answers, the refusals, the rows and the journal line of a counter that went back
  do not change.

## 6.0.0

- **Breaking:** `AwsSigner` is removed from `package:fiber_backend_services/backend.dart`. It only
  wrapped the signer of the engine, which the AWS clients of this package call themselves, and no
  project signed a request with it. Migration: a project that signs its own calls to AWS takes
  `AwsRequestSigner` from `package:fiber_backend_services/src/engine/kit.dart`.
- `TargetSession.accepts` and `SqlLiteral`, which nothing called, are removed: the engine checks
  the kind of server of a connection, and quotes what it writes into DDL.

## 5.0.1

- Requires `fiber_observable` 3.0.1 or later, its latest version.

## 5.0.0

- **Breaking:** takes `fiber_observable` 3.0.0, which this package exports. `ObservableBoolean` and
  `ObservableBooleanOrNull` are set with `set(bool)` in place of `setTrue()` and `setFalse()`.
  Migration: run `dart fix --apply`, which writes `set(true)` and `set(false)`, or replace the calls
  by hand.

## 4.1.8

- The engine at `engine-v1.25.0`, which also orders the checks of the authentication middlewares
  of `fiber_scribe_backend`. Nothing changes here.

## 4.1.7

- The engine at `engine-v1.24.0`, which keeps the sessions an instance knows are alive:
  `Sessions.isAlive` asks it whether a session checked less than ten seconds ago is trusted,
  reads the row otherwise and hands it what it found; a refresh and the revocations tell it the
  same as before. The 17 limits of `auth` read their count, window and penalties from the
  policy table of the engine; their keys, buckets and closing when Valkey cannot measure them
  stay here. The public API, the rows and the answers do not change.

## 4.1.6

- The order of the checks of a sign-in through Google, Apple or an OpenID Connect provider, and
  of the nonce it spends, runs in the engine at `engine-v1.23.0`: the limiter of the caller,
  Apple's authorization code, the identity token checked before the nonce is spent, the trade of
  the code at Apple, the credential already linked, the link to an account whose email both sides
  proved, the admission and the creation of a new account, and the revocation of Apple's grant
  after every refusal that follows the trade. `auth` checks the token, reads and writes the
  credentials, talks to Apple and creates the account. The public API, the rows, the calls to
  Apple and the answers do not change.

## 4.1.5

- The order of the checks of a sign-in runs in the engine at `engine-v1.22.0`: a password, an
  email or SMS code sent or confirmed, the second factor of an authenticator app, and the last
  steps every way in shares (ban, admission of the role, second factor, device, session, and the
  account read again once the session is written). The engine names each step and `auth` does
  it: the limiters, the tables, the hasher, the codes, the messages and the session. The public
  API, the rows, the messages and the answers do not change.
- A ticket of a second factor whose payload is not JSON now fails before the ban is read rather
  than after the notices; `auth` writes that payload itself, so no ticket it issued is concerned.
- `fiber_observable` ^2.1.0, its latest version.

## 4.1.4

- The engine at `engine-v1.21.0`, which also keeps the deliveries of the webhooks that
  `fiber_scribe_backend` receives. Nothing in this package changes.

## 4.1.3

- The one-time tokens run in the engine at `engine-v1.20.0`: it makes each code, link, ticket
  and passkey challenge, and judges each guess, while `OneTimeTokens` reads and writes the
  rows it asks for. `OneTimeTokens.maxAttempts` and `TokenPurpose.lifetime` read the policy
  table of the engine. The public API, the rows and the answers do not change.

## 4.1.2

- The engine at `engine-v1.19.1`, and the latest versions of `decimal` (^3.2.7),
  `test` (^1.34.0) and, for the tests, `crypto` (^3.0.8). Nothing else changes.

## 4.1.1

- The engine at `engine-v1.19.0`, which decides the refresh of a session step by
  step: the shape of the refresh token, the chain of its secrets, the turn of the
  current secret under a write conditioned on its digest, the retry answered the
  same within the grace, and the revocation of a session when an older secret of
  the chain comes back. `Sessions.refresh` does the reading and the writing it asks
  for; the roles asked, the tokens issued, the access tokens, the lines of the log
  and the rows left behind are those of 4.1.0, replayed against Postgres on 2000
  refreshes of a frozen seed and of two random seeds.

## 4.1.0

- The engine at `engine-v1.18.0`, which decides the delivery of an email step by step:
  the marker of an email a retry already sent, the recipients held back outside
  `MAIL_ALLOW` and those on the suppression list, the attachments gone from their
  bucket, the send again to the others when a server refuses some recipients only,
  the addresses a refusal puts on the suppression list, the lines of the log and the
  callbacks. The delivery of the mail queue does the reading and the writing it asks
  for; the calls of the cache, of the suppression list, of the buckets and of the
  `Mailer`, the lines of the log and the callbacks are those of 4.0.0, replayed against
  it. Its API does not change.
- `lib/lints.yaml` turns on `avoid_types_on_closure_parameters` as a warning: a closure
  takes the types of its parameters from where it is passed. A project that includes
  the file removes those types, which `dart fix --apply` does.

## 4.0.0

- Breaking: depends on `fiber_observable` 2.0.0, which it exports, and where the read-only
  view of an observable is `observable()` instead of `toObservable()`. Code that calls
  `.toObservable()` on an observable of this package calls `.observable()` instead.
  `ServiceScope.isInitialized` and `ServicesStartup.isInitialized` do not change.

## 3.2.14

- The engine at `engine-v1.17.0`, which streams a file to a bucket: the bytes counted
  against the largest size and the size announced, the metadata removed as they pass,
  the SHA-256 of the file as stored, the parts of 8 MiB with the last full part held
  back, and the signature of the first part. `BucketClient.uploadStream` hands the
  engine each chunk and sends the parts it answers to the store; the calls of the store,
  the refusals and the objects are those of 3.2.13, replayed against it. Its API does
  not change.
- A chunk that fills several parts at once hands them to the store one after the other
  once the engine cut them all, where 3.2.13 cut the next part only once the one before
  was sent: a body of one large chunk holds its parts in memory until they are sent.
- The token of an upload sent in parts to a route `Upload` is drawn by the engine from
  the random bytes of the system, 43 characters of base64url as before.

## 3.2.13

- The engine at `engine-v1.16.0`, which runs the realtime of the tables: the topics a
  change of a row goes out on, its event with the row, the row before or the key alone
  within 64 KiB, the line `change not announced on its key`, the publication tried again
  after 50, 200 and 800 milliseconds, the line `change not announced` and the metrics of
  an event sent or lost; and what a follower sees of an event, before and after its row
  is read again. `TableRealtime` hands the engine the bus, its log and its metrics, and
  keeps the reads under the rights of each caller, which still gather in one
  transaction per turn of the event loop. The events are those of 3.2.12 byte for byte,
  replayed against it. Its API does not change.
- Each publication of a change reaches the bus a few turns of the event loop later than
  in 3.2.12, through the lane of the table, and the waits between its tries run on the
  clock of the engine. The delay of an event is measured when the engine hears that the
  bus took it.
- A row whose `toJson` `jsonEncode` cannot write, such as one with a double that is not
  finite, throws before anything is logged, even for a change no topic takes; in 3.2.12
  it threw after the lines of the keys, only when a topic took the change.
- The value of the key column is read from the row as `jsonEncode` writes it: a value
  that is an object with its own `toJson` is keyed by what it writes rather than by its
  `toString()`. The generated models write plain values, whose topics do not change.

## 3.2.12

- The engine at `engine-v1.15.0`, which runs the presences: what a join, a track and a
  leave hold, tell and read, the renewal of every presence held, 32 topics at a time and
  one renewal at a time, the removal and the departure of the presences another instance
  let lapse, and the line `presences not held again`. `PresenceBoard` hands the engine
  its transport and its log, keeps the listeners of the changes and runs the timer of
  the renewals only while the engine holds a presence; what it holds, reads, removes and
  tells is that of 3.2.11, replayed against it. Its API does not change.
- `RealtimeBus` asks the engine how an event goes out, what a client that connects
  again replays, whether an event that came in is JSON and what a change of presence
  that came in reads as; the limits and the messages are those of 3.2.11.
- The board reads the wall clock in the engine rather than `DateTime.now()`: the same
  clock, read when the call is submitted, so a leave right after a join of the same
  socket still removes the field the join held.
- Each call of the transport reaches it a few turns of the event loop later than in
  3.2.11, through the lane of the board: calls running side by side may reach Valkey in
  another order, and a listener added right after a join may hear it.

## 3.2.11

- The engine at `engine-v1.14.0`, which runs the cache: the keys of a namespace, which
  entry a read serves and when a hit is computed again early, the computations the
  callers of a key share for fifty milliseconds, the lock that gives a computation to one
  instance, the wait for the value of another instance, the extension of the lock, the
  generation an entry is written in and the lifetime with its jitter. `CacheClient` reads
  and writes the store of `CacheStore.current`, reads its model and runs the computation
  of the caller, in the zone the caller started it in, when the engine asks; what it
  reads, takes, extends, writes and gives back is that of 3.2.10, replayed against it.
  `LocalFlight`, `refreshesEarly`, `CacheEntry` and the fill of the stampede are gone,
  their logic runs in the engine; none of them was exported.
- An early refresh starts once `upsert` answered the value it refreshes, rather than
  before: its claim of the lock, its computation and its write come a few turns of the
  event loop later. A test that reads the refreshed value waits for it.
- An extension of the lock that the store fails with an error, not an exception, is
  logged as the failure of `extend`, where it escaped the timer as an uncaught error of
  the zone of the caller.
- An extension still in flight when the computation ends is waited for before the value
  is written.
- `setMany` encodes its values before it touches the store: a model whose `toJson`
  throws now throws before the locks are removed and the generation read.
- The lines `cache store failed, answering as a miss` of the steps of a fill or a refresh
  and `early refresh failed, the current value is still served` are written by the engine
  through the logger of the scope `cache`, in the zone of the caller, as before.
- The locks and the generations carry a token made by the engine, a UUID v7 as before.

## 3.2.10

- The engine at `engine-v1.13.1`, which runs the scheduler of the crons: it takes the
  occurrences and the retries due at each tick, renews the running leases, takes the lock
  of an occurrence and the running lease of a cron, reads its pause, runs the work in
  the slots up to its timeout, tries a failure again later and tells the observers each
  step. `Scheduler` keeps the store, the pauses, the observers and the work, the same as
  before. What it takes, renews, gives back, reads and tells is that of 3.2.9, replayed
  against it. `TryRunner`, `OccurrenceStarter`, `OccurrenceLock`, `RunningLease`,
  `ScheduledCron` and `Slots` are gone, their logic runs in the engine.
- `tick()` answers how many tries it started, as before, but their first steps, the
  lock of the occurrence and the reading of its pause, run once it returned instead of
  before; `settled()` waits for them.
- `Scheduler` refuses a schedule with no occurrence within thirty years when it is built,
  with a `StateError`, where it threw at the first tick.
- The lines `occurrence triggered`, `cron work ended after its timeout`, `cron observers
  still running, no longer waited for` and those of the running lock are written by the
  engine through the logger of the scope `cron`, once their step happened. The line
  `cron work failed`, which only a fault of the scheduler itself could write, is gone.
- The locks of the crons carry a token made by the engine, a UUID v7 as before.

## 3.2.9

- The engine at `engine-v1.12.0`, which publishes the delayed jobs and relays the outbox
  of the queues: it leases the due jobs, publishes them sixteen at a time, deletes,
  delays or buries each one, takes the committed rows of the outbox, sends each job
  through its gate and parks or publishes it, and runs the two loops that wait half a
  second, then longer after a failure, logging an outage once and its end once.
  `PostgresDelayedJobs`, `ValkeyDelayedJobs` and `QueueOutbox` keep the broker, the locks
  of the unique jobs and the sorted set of Valkey, and log the lines the engine gives
  them, the same as before. What they send, write and log is that of 3.2.8, replayed
  against it. `PollingLoop` is gone, its loop runs in the engine.
- The relay of the outbox and the promotion of the delayed jobs run in a transaction of
  their own on the pool, also when called inside a transaction.
- The time limit of a turn of the outbox bounds the calls to the broker, to the locks of
  the gates and to Valkey, not the statements that park a job in `__queue_delayed__`,
  which are part of the transaction of the turn: a job parked there is no longer counted
  as failed when the limit falls while it is written.

## 3.2.8

- The engine at `engine-v1.11.0`, which runs the consumer of each queue: it asks the
  broker for what fits in the free slots, hands the messages to the handler in groups,
  keeps them hidden while they run, holds the queue for a job over a limit the whole queue
  shares, and parks, buries or acknowledges each message in an order that never loses one.
  `Worker` keeps the broker, the delayed jobs, `JobJudge` and the handler, run in the zone
  the worker was built in, and writes the lines the engine gives it, the same as before.
  What a queue sends to its broker and logs is that of 3.2.7, replayed against it.
- A handler starts a little after the turn that received its message answers, once the
  engine handed it to the isolate, rather than within that turn; `QueueCapability.drain`
  still waits for every handler it started. `Worker.close` drops the worker of the engine,
  which `QueueCapability` calls when it stops.

## 3.2.7

- The engine at `engine-v1.10.0`, which runs the reactions to the changes of the tables:
  it installs the captures, claims the changes from the outbox, tries a failed one again
  later or marks it failed, runs the delivery loop and keeps the follows of the tables the
  realtime watches. `Reactions` keeps the reactions declared, runs the one each change
  names, and logs what the engine tells, with the same lines as before. The statements and
  their order are those of 3.2.6, replayed against what it sent.
- `Postgres.changeBacklog` and `Postgres.retryFailedChanges` run on the pool in a
  statement of their own, also when called inside a transaction.

## 3.2.6

- The engine at `engine-v1.9.0`, which compiles the statements of the typed queries: a
  query sends the tree of its conditions, its order, its bounds, its lock and what it ends
  with, and receives the whole statement in one call, with the owner filter of its table
  and of each related table, the rows marked deleted and the place of a cursor already
  added. Reads, pages by offset and by cursor, samples, counts, sums and other aggregates,
  groups with their `having`, the counts and the rows of a relation and the update,
  delete, purge, restore and transfer of a query go through it, and the topics of the
  realtime tell two conditions apart by it. Their behaviour is unchanged; Dart keeps the
  values, refuses a text holding NUL and runs each statement.

## 3.2.5

- The engine at `engine-v1.8.0`, which decides the owner filter and writes the statements
  of the writes of a table: the rows a caller reaches, its own, those of its groups and
  those a policy grants; the owner a row it writes receives, or its refusal; whether a
  statement runs plain or under the settings of the row-level security, and whether it is
  journaled as a bypass; the update, delete, purge, restore and transfer of a query, the
  inserts, the upserts and `updateEach`; the export of the rows of an account; and the
  bounds of the values a column holds. Their behaviour is unchanged; Dart keeps the values,
  numbers the parameters and runs each statement.

## 3.2.4

- The engine at `engine-v1.7.0`, which decides the life cycle of a server: which
  capabilities open from the environment and the project, in what order, which tables
  register, the order their work starts and they close (`CapabilitiesStartup`), and how
  overlapping calls to `Services.initialize()` and `Services.close()` (`ServicesStartup`)
  and to a registry (`ServiceScope`) are joined, waited for or undone. Their behaviour is
  unchanged; Dart keeps the services, the futures and the callbacks and runs each step.

## 3.2.3

- The engine at `engine-v1.6.0`, which runs the transactions of Postgres itself:
  `Postgres.transaction`, `Postgres.serializable` and every statement of their bodies keep
  their behaviour and their round trips, but the deferred `BEGIN`, the settings of each
  statement, the savepoints of nested bodies and guarded writes, the order of statements
  started at once, the end and the fate of the connection are decided by the engine, and
  the zone of a body holds only its handle. The public API does not change.

## 3.2.2

- The engine at `engine-v1.5.0`, which also decides the idempotency of a write for
  `fiber_scribe_backend`. Nothing of this package changes; a project takes the backend and
  the services on the same engine.

## 3.2.1

- The engine at `engine-v1.4.0`, which answers the readiness probe of a server itself:
  `Postgres.open` hands its main pool, and `Valkey.open` its client, to the probe, which
  checks them with `SELECT 1` and `PING`. A pool or a client that closes is forgotten, so a
  reopen leaves the new one checked.
- The tag `v3.2.0` holds the code of 3.1.0, pushed by mistake: use `v3.2.1`.

## 3.1.0

- The engine at `engine-v1.3.0`, which counts the rate limits whole: `ValkeyRateLimiter`,
  the limiter of a process that never opened Valkey and `MemoryRateLimiter` each count on a
  `RateCounter` of the engine, which checks the limit and the bucket, remembers the blocks
  Valkey answered, leaves Valkey alone for a second after a failure then probes it with a
  single call, and meanwhile counts a limit that fails open in memory and refuses one that
  fails closed as unavailable. `RateLimit.check` asks the engine too.
- `UnprovenQuota` applies the quota of failed proofs through the engine, which holds it.
- `RateLimiter.counter`, the counter the server of `fiber_scribe_backend` admits each call
  on, and `RateLimiter.useLimiter`, for a test that counts on a Valkey it controls. A port
  a test sets by hand reaches the checks of the services, not the admission of a call.
- `ValkeyRateLimiter.maxBucketLength` and `ValkeyRateLimiter.outagePause` are read from
  the engine, and `UnprovenQuota.limit` is gone, the engine holding the quota; all three
  are exported by `backend.dart` only, the library the server reads.

## 3.0.0

- The engine at `engine-v1.1.0`, which holds the rules of policy: the waits, tries, leases
  and batches of the reactions, the queues, the cache, the presence, the mail, the SMS, the
  uploads and the sessions are read from it once per isolate, a failed job is settled as
  it decides, a refused serializable transaction runs again when it says, and the three
  database addresses are read in one call with the rule of the pooler.
- Breaking: those values are no longer `const`, such as `Reactions.interval` or
  `Sessions.accessLifetime`, so they cannot appear in a constant expression;
  `Postgres.serializableAttempts` is gone; `DeadLetters.take` takes `max` as `int?`, the
  most when not given.

## 2.0.2

- The engine at `engine-v1.0.3`, which wakes an isolate through a native port: an isolate
  that ends with a Valkey subscriber it never closed no longer crashes the process at the
  next event of the subscription, and the engine stops the subscription itself.

## 2.0.0

- The capabilities come here from `fiber_scribe_backend`, which keeps the HTTP server: the
  tables of Postgres, the cache, the queues, the crons, the stored files, the mail, the
  SMS, the accounts and the realtime families (`capabilities.dart`), with their clients,
  `Environment`, `Logger` and `Metrics` (`process.dart`), the values every family shares
  (`types.dart`) and the rate limiter. `fiber_scribe_services.dart` exports them all.
- `Services.initialize()` opens the capabilities the environment configures, with the
  `ProjectCapabilities` the generated registry gives, before the first service, and
  starts their queues and crons once the last service is created; `Services.close()`
  closes them after the services, in the reverse order.
- `testing.dart` brings the doubles of the capabilities: `MemoryMailer`, `SmsOutbox`,
  `MemoryBroker`, `MemoryObjectStore`, `MemoryCacheStore`, `MemoryRateLimiter`,
  `TestDatabase`, `FixedClock`, `LogRecorder` and the conformity suites.
- `AuthCapability.isOpen`; the middleware that proves the bearer of an access token
  stays in `fiber_scribe_backend`.
- The package depends on `engine`, the binding of the compiled engine, from the private
  repository `d-fiber/fiber_scribe`.

## 1.0.0

- `@Service({name, isLazy, order, isInternal})` and `ServiceImpl`, with `init()` and
  `dispose()`.
- The registry `lib/gen/services.dart`, written by `scribe generate`: `Services`, one
  typed getter per service grouped by folder, with `Services.initialize()`,
  `isInitialized` and `close()`.
- `Services.register<T>()` and `startServicesForTest`, in `testing.dart`, for the tests.
- `ServiceSetupError` and its four errors, each saying what to write.
- `lints.yaml`, the rules of analysis of a services package.

## fiber_scribe_backend 10.0.1

- The development server no longer reloads for a change under `.build/`, where `scribe_cli` 3
  writes the output of `scribe build`, as it already ignored `build/`, `.dart_tool/` and `.git/`.
- Every internal function, method and constructor takes at most one positional parameter, the
  others by name. The public API is the same as in 10.0.0. The members that keep two positional
  parameters have their signature imposed from outside: `RouteSocket.close([code, reason])`
  mirrors `WebSocket.close`, the matchers of the status override `Matcher.matches` and
  `Matcher.describeMismatch`, and the handler of the errors the engine reports is an
  `onError` callback of the engine, `void Function(Object, StackTrace)`.
- No dependency is held back.

## fiber_scribe_backend 10.0.0

One major for the naming guide of Fiber: setup is `initialize`, teardown `dispose`, nothing says
`watch` or `open` in the sense of a setup, and a public member takes at most one positional
parameter. It takes `engine` 6.0.0 (core 1.41.0) and `fiber_scribe_services` 10.0.1, and needs
Dart 3.13. No dependency is held back.

- **Breaking**: takes `fiber_scribe_services` 10.0.1: see the changelog of its 10.0.0 for the
  capabilities, whose lifecycle is static (`Valkey.initialize`, `Valkey.isInitialized`, `Valkey.dispose`, ...), the
  selectors of the tables, the caches and the buckets, `ServiceImpl.initialize` in place of `init`,
  and `NotInitializedError` in place of `BindingError` and `ServicesNotInitializedError`. The log
  line of a capability that is ready says `initialized` (it said `opened`).
- **Breaking**: `ScribeServer.init(address, port)`, the setup of a project, is
  `ScribeServer.initialize(address:, port:)`. The server calls it; the generated server overrides it.
- **Breaking**: `closeOnSignal` is `shutDownOnSignal`, after the shut down it runs.
- **Breaking**: the members below take their second and later arguments by name.
- **Breaking**: `Message.json()`, and so `Request.json()` and `Response.json()`, give an `Object?`
  rather than a `dynamic`, so a route reads the body with a pattern
  (`if (await request.json() case {'name': final String name})`) and passes `avoid_dynamic_calls`.
- **Breaking**: the `logger` of `requestLogger` takes `message:` and `isError:` by name.
- `lib/lints.yaml`, which every scribe project includes, no longer excludes `build/**` from the
  analysis and no longer turns `close_sinks` off. The package keeps no analysis exclude and no
  `// ignore`.

| Removed | Replacement |
| --- | --- |
| `ScribeServer.init(address, port)` | `ScribeServer.initialize(address: address, port: port)` |
| `closeOnSignal(server)` | `shutDownOnSignal(server)` |
| `serve(handler, address, port)` | `serve(handler, address: address, port: port)` |
| `ScribeRoute(pattern, endpoints)` | `ScribeRoute(pattern, endpoints: endpoints)` |
| `Subscription.typed(route, (route) => route.receive)` | `Subscription.typed(route, receiveOf: (route) => route.receive)` |
| `Request(method, uri)` | `Request(method, uri: uri)` |
| `UploadedFile(name, contentType, bytes)` | `UploadedFile(name, contentType: contentType, bytes: bytes)` |
| `ReceivedFile(name, size, read)` | `ReceivedFile(name, size: size, read: read)` |
| `ReceivedFile.fromBytes(name, bytes)` | `ReceivedFile.fromBytes(name, bytes: bytes)` |
| `PaginationContext(context, page)` | `PaginationContext(context, page: page)` |
| `ReceiveContext(context, message)` | `ReceiveContext(context, message: message)` |
| `UploadStartContext(context, body, name:, size:)` | `UploadStartContext(context, body: body, name:, size:)` |
| `UploadContext(context, body, file)` | `UploadContext(context, body: body, file: file)` |
| `WebhookSignature.verifies(headers, body, now)` | `WebhookSignature.verifies(headers: headers, body: body, now: now)` |
| `requestLogger(logger: (message, isError) => ...)` | `requestLogger(logger: ({required message, required isError}) => ...)` |
| `expectBody(result, body)` | `expectBody(result, body: body)` |
| `expectJsonBody(result, body)` | `expectJsonBody(result, body: body)` |
| `Future<dynamic> json()` of `Request`, `Response` | `Future<Object?> json()` |

`RouteSocket.close([code, reason])` keeps its name and its two optional positional parameters: it
mirrors `WebSocket.close` of `dart:io`, as `HttpServer.close` does for the server of the engine.

## fiber_scribe_backend 9.0.0

- **Breaking**: takes `engine` 5.0.0 and `fiber_scribe_services` 9.0.0 (core 1.40.0, contract
  4.0.0). The values of a Postgres row read what they refused until now: a year before the era as its
  proleptic year (1 BC is the year 0), an offset with seconds (the local mean time of an old instant,
  a `timetz` such as `12:00:00+05:30:15`) to the second, and an interval under every `IntervalStyle`
  (`postgres`, `sql_standard`, `postgres_verbose`, `iso_8601`). `infinity` throws
  `infinity is not a DateTime` or `infinity is not a Duration`, and an interval in years
  `An interval in years has no fixed length`, rather than the message of a text that does not read.
- The time zones are those of IANA 2026f.
- See the changelog of `fiber_scribe_services` 9.0.0 for the changes made there. A sign-in by a code
  while the mail or the SMS is closed now answers `SignInRefusal.mailUnavailable` or
  `smsUnavailable`, and some signatures of `StateStore` change.
- A `304` sends no `Content-Type`. It has no content, so no type (RFC 9110, section 15.4.5), but the
  server gave it the `text/plain; charset=utf-8` of a response that names no type. A `304` a route
  answers itself is sent without one too.

## fiber_scribe_backend 8.2.0

- Takes `engine` 4.2.0 and `fiber_scribe_services` 8.2.0. The engine reads the sealed file
  `environment.sealed.json` (the environment, its key and the opening of each value) with the same
  values and errors as before. Nothing changes for a project.

## fiber_scribe_backend 8.1.0

- Takes `engine` 4.1.0 and `fiber_scribe_services` 8.1.0. The engine reads the values of a Postgres
  row (times, dates, intervals, `bytea`, date and time ranges, network card addresses) and writes the
  SQL of upkeep (purges, history, row estimate, refresh) and the encryption of a database address.
  Reading a row of these types is about 44% faster. Nothing changes for a project.

## fiber_scribe_backend 8.0.0

Takes `engine` 4.0.0 and `fiber_scribe_services` 8.0.0, which fix old rules the move to Rust kept;
see the changelog of `fiber_scribe_services` 8.0.0 for the sign-in, sign-up, queue and SMS answers
that change. In this package:

- `Request.defaultMaxBodyBytes` and `Request.defaultBodyTimeout`, raised before the server starts,
  now reach a request no engine route matches: the server hands them to the engine as the bounds of
  its fallback, where the engine kept 16 MiB and 30 seconds of its own.
- A `304` keeps the `Cache-Control`, `Content-Location`, `Date`, `Expires` and `Vary` of the `200` it
  replaces (RFC 9110, section 15.4.5), each with all its values, rather than the `ETag` alone.
- An `ETag` an endpoint sets on a JSON read is kept and matched against `If-None-Match`, weak or not,
  and the body is no longer hashed; it used to be replaced by the SHA-256 of the body. A content type
  that starts with `application/json`, `application/jsonx` included, is still tagged, as documented.

## fiber_scribe_backend 7.1.2

- Takes `engine` 3.2.0 and `fiber_scribe_services` 7.1.3: the `ETag` of the JSON answer of a `GET`
  and whether its `If-None-Match` holds it come from one call of the kit (`conditionalRead`),
  where the backend hashed through the kit and matched the header itself. Answers are unchanged.
- Tests only: the test of a socket older than `maxSocketAge` checks its close, code 4503 and
  reason `reconnect`, and no longer bounds the wall clock to 2 s, which a loaded machine could
  miss (#109).

## fiber_scribe_backend 7.1.1

- Takes `engine` 3.1.0 and `fiber_scribe_services` 7.1.1. The engine decides the delivery of an
  SMS (the number held back outside `SMS_ALLOW`, the marker that keeps a retried message from
  reaching its number twice, what each answer of the provider leaves behind, the lines of the log
  with the numbers masked) and the rules of a message and of `SMS_ALLOW`. Nothing changes for a
  project.

## fiber_scribe_backend 7.1.0

- Takes `engine` 3.0.0 and `fiber_scribe_services` 7.1.0. The engine bounds the body of a request
  in flight under the bound of an endpoint or of `Request.defaultMaxBodyBytes`, carries the port
  of the peer apart from its address, opens the trace of the request, and refuses a status or a
  header it cannot send with a 500 and the reason in its log; the backend no longer checks them.
  Answers are unchanged. The log of a status outside 200 to 599 now reads `a route answered a
  status it may not send, answered 500`, with a status past 65535 logged as 65535 and one below
  0 as 0, and the log of a value the engine cannot send names the status first when both fail.

## fiber_scribe_backend 7.0.2

- Takes `engine` 2.2.0 and `fiber_scribe_services` 7.0.2: the departure of a push outside a
  transaction, the statements of the delayed jobs and of the outbox, the rules of the drain and of
  the dead letters, and the locks of the cache store on Valkey are decided by the engine. Nothing
  changes for a project.

## fiber_scribe_backend 7.0.1

- Takes `engine` 2.1.0 and `fiber_scribe_services` 7.0.1: the sign-up by password, how a device
  stands, the token of a new trust and the small rules of `auth` (limiter keys and buckets, links,
  secrets) are decided by the engine. Nothing changes for a project.

## fiber_scribe_backend 7.0.0

- Breaking: takes `engine` 2.0.0 and `fiber_scribe_services` 7.0.0, whose record types are now
  named classes. The backend's own code follows: the headers it hands the engine are
  `HeaderField`s, the presence frames `FramedPresence`s, a route match a `RouteMatch`, and a
  replay tells `isComplete`. A project that reads those types through the backend, such as the
  `KeptEvents` of a replay or the rows of `exportOwner`, reads their fields by name.

## fiber_scribe_backend 6.0.7

- Takes `fiber_scribe_services` 6.2.2 and `engine-v1.30.0`, where the engine keeps the keys of the
  identity providers (when they are fetched again, how long they hold, the discovery document of an
  OpenID Connect provider), signs the client secret of Apple and holds the rules of the OpenID
  Connect settings. Nothing public changes and every answer stays the same.

## fiber_scribe_backend 6.0.6

- The engine table, the start of a server isolate and the identity of an engine request are small
  named classes instead of records, as are the helpers of the tests. Nothing public changes.
- Five tests that failed under load are stable: the clients of `serve_test` and `body_test` stop
  writing once the server cut the connection and expect the reset it may cause, and the request of
  `alchemy_test` from another address tries each address of the machine and waits for one while
  an interface reconnects.

## fiber_scribe_backend 6.0.5

- Takes `fiber_scribe_services` 6.2.0 and `engine-v1.29.0`, where the engine orders the changes
  of an email or a phone, the deletion of an account, the proof of an email, the move to another
  role, the bans and the passkeys, and judges whether a ban holds. The answers do not change, but
  one: once an address is replaced or a passkey added or removed, a notice that cannot be sent is
  logged and the change answers its success instead of an error.

## fiber_scribe_backend 6.0.4

- Takes `fiber_scribe_services` 6.1.0 and `engine-v1.28.0`, where the engine orders the changes
  of a password, the request of a reset and the reauthentication of a session, judges whether a
  session is recent and draws its first secret. The answers do not change, but one: once a change
  of an account is written, a notice that cannot be sent is logged and the change answers its
  success instead of an error.

## fiber_scribe_backend 6.0.3

- Takes `fiber_scribe_services` 6.0.2 and `engine-v1.27.0`, where the engine draws the secrets of
  the authenticator apps and the recovery codes, judges their codes and orders their changes. The
  answers do not change.

## fiber_scribe_backend 6.0.2

- Takes `fiber_scribe_services` 6.0.1 and `engine-v1.26.0`, where the engine orders the sign-ins
  by passkey and holds their rules. The answers do not change.

## fiber_scribe_backend 6.0.1

- The server no longer redoes in Dart what the engine already does for every request it serves:
  `requestScope` takes the request identifier and the client address from the engine alone, and
  the engine alone sends back `x-request-id`, drops `Content-Length` outside `HEAD`, refuses a
  header name that is not a token or a framing header, and cuts the reason of a refused
  subscription to 123 bytes. The answers do not change; the log of a refused framing header names
  it in lower case. A request built in memory, as in a test, now gets a new identifier and no
  address in `requestScope` instead of failing on its missing connection.

## fiber_scribe_backend 6.0.0

- **Breaking:** `basicAuthentication` and `bearerAuthentication` take only `authenticator`, which
  is now required; the deprecated `userFromCredentials` and `userFromToken` are removed.
  Migration: pass `authenticator: (context, username, password) async => ...` or
  `authenticator: (context, token) async => ...`, ignoring the context if it is not needed.
- **Breaking:** `FormData` is no longer a `Map`: its deprecated map members (`[]`, `[]=`, `keys`,
  `values`, `clear`, `remove` and those of `MapMixin`) are removed. Migration: read
  `form.fields['name']` and `form.files['name']`.
- **Breaking:** takes `fiber_scribe_services` 6.0.0, which removes `AwsSigner` from
  `package:fiber_backend_services/backend.dart`. Migration: sign with `AwsRequestSigner` of
  `package:fiber_backend_services/src/engine/kit.dart`.

## fiber_scribe_backend 5.0.1

- Takes `fiber_scribe_services` 5.0.1, its latest version.

## fiber_scribe_backend 5.0.0

- **Breaking:** takes `fiber_scribe_services` 5.0.0, which this package exports with
  `fiber_observable` 3.0.0: `ObservableBoolean` and `ObservableBooleanOrNull` are set with
  `set(bool)` in place of `setTrue()` and `setFalse()`. Migration: run `dart fix --apply`, which
  writes `set(true)` and `set(false)`, or replace the calls by hand.

## fiber_scribe_backend 4.1.8

- The checks of `basicAuthentication`, `bearerAuthentication` and `cookieAuthentication` (and so
  of `accountAuthentication`) run in the order the engine at `engine-v1.25.0` decides: whether
  the middleware applies, the screen of cookies from another site, the reading of the
  credentials, the quota of failed proofs of the address, the project's check, then the count
  of a failure or the return of a reserved place. The answers, the counts and the caller
  recorded do not change. `fiber_scribe_services` 4.1.8.

## fiber_scribe_backend 4.1.7

- `fiber_scribe_services` 4.1.7 on `engine-v1.24.0`, which keeps the sessions an instance knows
  are alive and the values of the limits of `auth`. The routes, their answers and the rows they
  leave do not change.

## fiber_scribe_backend 4.1.6

- `fiber_scribe_services` 4.1.6 on `engine-v1.23.0`, which orders the sign-ins through Google,
  Apple or an OpenID Connect provider step by step. The routes, their answers and the rows they
  leave do not change.

## fiber_scribe_backend 4.1.5

- `fiber_scribe_services` 4.1.5 on `engine-v1.22.0`, which orders the checks of a sign-in step
  by step. The routes, their answers and the rows they leave do not change.

## fiber_scribe_backend 4.1.4

- The deliveries a `Webhook` takes or handled are kept by the engine at `engine-v1.21.0`
  (`WebhookDeliveries`), with `fiber_scribe_services` 4.1.4. The Valkey key, the marks, their
  durations and the answers of the route do not change, so instances on 4.1.3 and 4.1.4 share
  the same deliveries during a rollout.

## fiber_scribe_backend 4.1.3

- `fiber_scribe_services` 4.1.3 on `engine-v1.20.0`, which makes and judges the one-time
  tokens in the engine. Nothing of the backend changes.

## fiber_scribe_backend 4.1.2

- `fiber_scribe_services` 4.1.2 on `engine-v1.19.1`, and the latest versions of
  `http_parser` (^4.1.3), `mime` (^2.1.0), `test` (^1.34.0), `vm_service` (^15.4.0) and,
  for the tests, `crypto` (^3.0.8). Nothing else changes.

## fiber_scribe_backend 4.1.1

- `fiber_scribe_services` 4.1.1 on `engine-v1.19.0`, whose engine decides the refresh
  of a session step by step. The tokens a refresh issues, the sessions it revokes and
  the lines of the log are as before. Nothing of the backend changes.

## fiber_scribe_backend 4.1.0

- `fiber_scribe_services` 4.1.0 on `engine-v1.18.0`, whose engine decides the delivery
  of an email step by step. The calls of the cache, of the suppression list, of the
  buckets and of the `Mailer`, the lines of the log and the callbacks of the mail are as
  before. Nothing of the backend changes.
- `lib/lints.yaml` turns on `avoid_types_on_closure_parameters` as a warning: a closure
  takes the types of its parameters from where it is passed. A project that includes
  the file removes those types, which `dart fix --apply` does.

## fiber_scribe_backend 4.0.0

- Breaking: `fiber_scribe_services` 4.0.0, which this package exports with
  `fiber_observable` 2.0.0, where the read-only view of an observable is `observable()`
  instead of `toObservable()`. Code that calls `.toObservable()` on an observable calls
  `.observable()` instead. Nothing else of the backend changes.

## fiber_scribe_backend 3.3.12

- `fiber_scribe_services` 3.2.14 on `engine-v1.17.0`, whose engine streams a file to a
  bucket and draws the token of an upload sent in parts. The calls of the store, the
  refusals and the objects of a route `Upload` are as before. Nothing of the backend
  changes.

## fiber_scribe_backend 3.3.11

- `fiber_scribe_services` 3.2.13 on `engine-v1.16.0`, whose engine runs the realtime of
  the tables. The events of a change and what each follower sees are as before; each
  publication reaches Valkey a few turns of the event loop later. Nothing of the backend
  changes.

## fiber_scribe_backend 3.3.10

- `fiber_scribe_services` 3.2.12 on `engine-v1.15.0`, whose engine runs the presences of
  the sockets and the decisions of the realtime bus. What a presence holds, reads,
  removes and tells is as before; each call of the transport reaches Valkey a few turns
  of the event loop later. Nothing of the backend changes.

## fiber_scribe_backend 3.3.9

- `fiber_scribe_services` 3.2.11 on `engine-v1.14.0`, whose engine runs the cache. What a
  cache reads, takes, extends, writes and gives back is as before; an early refresh
  starts once `upsert` answered. Nothing of the backend changes.

## fiber_scribe_backend 3.3.8

- `fiber_scribe_services` 3.2.10 on `engine-v1.13.1`, whose engine runs the scheduler of
  the crons. What a cron locks, reads, tells and logs is as before; the first steps of a
  try run once `tick()` returned. Nothing of the backend changes.

## fiber_scribe_backend 3.3.7

- `fiber_scribe_services` 3.2.9 on `engine-v1.12.0`, whose engine publishes the delayed
  jobs and relays the outbox of the queues, with the loops behind both. What a queue
  sends, writes and logs is as before; the relay and the promotion run in a transaction
  of their own. Nothing of the backend changes.

## fiber_scribe_backend 3.3.6

- `fiber_scribe_services` 3.2.8 on `engine-v1.11.0`, whose engine runs the consumer of
  the queues: the receives, the groups, the leases, the timeouts and the order in which
  each message is settled. What a queue sends to its broker and logs is as before; a
  handler starts a little after the turn that received its message. Nothing of the
  backend changes.

## fiber_scribe_backend 3.3.5

- `fiber_scribe_services` 3.2.7 on `engine-v1.10.0`, whose engine runs the reactions to
  the changes of the tables: the installation of the captures, the delivery from the
  outbox, its loop and the follows of the tables. Reactions and realtime behave as before.
  Nothing of the backend changes.

## fiber_scribe_backend 3.3.4

- `fiber_scribe_services` 3.2.6 on `engine-v1.9.0`, whose engine compiles the statements
  of the typed queries from their tree, one call per statement, with the owner filter and
  the rows marked deleted. Queries and writes behave as before. Nothing of the backend
  changes.

## fiber_scribe_backend 3.3.3

- `fiber_scribe_services` 3.2.5 on `engine-v1.8.0`, whose engine decides the owner filter
  and writes the statements of the writes of a table: the rows a caller reaches, the owner
  a row receives, the settings of the row-level security, the export of an account and the
  bounds of a column. Queries and writes behave as before. Nothing of the backend changes.

## fiber_scribe_backend 3.3.2

- `fiber_scribe_services` 3.2.4 on `engine-v1.7.0`, whose engine decides the life cycle of a
  server: which capabilities open, in what order, and how a start and a close that overlap
  are joined or waited for. `ServicesStartup.initialize` and `closeCurrent` behave as before.
  Nothing of the backend changes.

## fiber_scribe_backend 3.3.1

- `fiber_scribe_services` 3.2.3 on `engine-v1.6.0`, whose engine runs the transactions of
  Postgres itself: a route that writes in `Postgres.transaction` sends the same statements in
  the same round trips. Nothing of the backend changes.

## fiber_scribe_backend 3.3.0

- The engine decides the idempotency of a write (`engine-v1.5.0`, with
  `fiber_scribe_services` 3.2.2): whether a request is kept under its `Idempotency-Key` (the
  method, the bounds of the key, its owner), what a send of the key gets (the route runs, a
  409 with its message, or the answer replayed, a kept answer marked `no-store` forgotten),
  and whether an answer is kept and with which headers. The answers are the same as before,
  byte for byte; the backend reads the body, runs the route and sends what the engine says.

## fiber_scribe_backend 3.2.1

- Refers to `fiber_scribe_services` by its tag `fiber_scribe_services-v3.2.1` (the same commit
  as `v3.2.1`): pub tells git refs apart by name, so a project that takes the services by
  the new form of tag now resolves with the backend.

## fiber_scribe_backend 3.2.0

- The engine answers `/_health/live`, `/_health/ready`, the other paths below `/_health`
  and `/_metrics` itself, on its own threads, with the same answers as before: the probes
  no longer wait behind the requests of the routes. `METRICS_TOKEN` goes to the engine at
  start, which refuses one under 32 characters without quoting it. `withHealth`,
  `HealthCheck` and `withMetrics`, which were internal, are gone.
- `requestLogger` hands each request to the kit of the engine, which writes its line: the
  masked path, the time taken and the line of text, the same as before.
- `fiber_scribe_services` 3.2.1 and the engine at `engine-v1.4.0`.

## fiber_scribe_backend 3.1.0

- `fiber_scribe_services` 3.1.0 and the engine at `engine-v1.3.0`, which admits each call of
  a route whole: the quota of failed proofs of its address, the proof of the caller its
  route allows, the internal secret of a service included, and the rate limit of the route,
  with the message and the wait of each refusal. `Endpoints` hands it what only the request
  knows, and runs `verify` of a webhook when the engine asks for it; the authentication
  middlewares apply the quota through it too.
- A test that counts the admission of a call on a limiter of its own puts it in place with
  `RateLimiter.useMemory` or `RateLimiter.useLimiter`; a port set by hand no longer
  reaches it.

## fiber_scribe_backend 3.0.0

- `fiber_scribe_services` 3.0.0 and the engine at `engine-v1.1.0`, which hold the rules of
  policy of scribe in the engine. Breaking through what this package exports from it: the
  waits, tries, leases and batches such as `Reactions.interval` or
  `Sessions.accessLifetime` are no longer `const`, `Postgres.serializableAttempts` is gone,
  and `DeadLetters.take` takes `max` as `int?`.

## fiber_scribe_backend 2.0.0

- `Internal` replaces the route `Service`: the `POST` only the services of the project call,
  with the secret of `INTERNAL_SECRET`. `Service` is now only the annotation of
  `fiber_scribe_services`.
- The capabilities, their clients, `process.dart`, `types.dart` and the rate limiter move to
  `fiber_scribe_services`, which this package depends on and re-exports from
  `fiber_scribe_backend.dart`; `capabilities.dart`, `process.dart` and `types.dart` are no
  longer libraries of this package.
- `ScribeServer.initializeServices`, which the generated server overrides with the
  `Services.initialize()` of the project, replaces `queues`, `crons`, `roles` and
  `registerMigrations`: the services open the capabilities. `registerModels` stays, for the
  hot reload. The server releases the services and closes the capabilities once it stopped
  serving.
- The authentication of `auth` around the routes is `accountAuthentication()` of the
  server, put once `AuthCapability.isOpen`.
- A project keeps its routes in `backend/lib/`.

## fiber_scribe_backend 1.0.0

- The routes of a scribe project: one class per method (`Get`, `Post`, `Put`, `Patch`,
  `Delete`, `Head`, `Options`), typed by the body it receives, returning a `Result`.
- `Subscription`, `Upload` and `Webhook` endpoints, the idempotency of a write, and the
  `Middleware` a `_middleware.dart` file wraps its folder with.
- `ScribeServer` and `serve`, on the compiled engine of scribe: health, metrics, access
  log, rate limits, authentication and WebSockets.
- The capabilities a project declares: the tables of Postgres, the mail, the SMS, the
  queues, the crons, the cache, the stored files, the realtime families and the accounts.
- `Environment`, `Logger`, `TraceContext` and `Metrics`, the process of a server.
- `Refusal`, `Clock`, `Identifier`, `Size`, the pagination and `JsonModel`, the vocabulary
  every family shares.
- `testing.dart`: `TestRequestContext`, the matchers of a `Result` and the doubles of each
  capability.
- `lints.yaml`, the rules of analysis of a scribe project.
