# services_example_services

This is the `services/` package of a scribe project. It shows `fiber_backend_services` at work in a small todo list whose services read every capability of the package. It was created with `scribe create`, its capabilities are declared in `example.alchemy/`, and `scribe generate` wrote `lib/gen/`.

| Capability | Declared as | Used by |
| --- | --- | --- |
| Database | the table `todos`, with realtime | `TodoService` adds, completes and lists the todos |
| Realtime | the family `typing` | `TodoService.type` tells who is typing on a todo |
| Cache | the cache `stats`, kept for a minute | `TodoService.stats` counts the todos once a minute |
| Queue | the queue `reminders`, handled by `deliverReminder` | `ReminderService.remind` pushes a reminder |
| Mail | the email `reminder` | `deliverReminder` mails the reminder |
| SMS | the SMS `reminder` | `deliverReminder` texts the reminder |
| Cron | the cron `purgeDone`, every night at three | `purgeDone` deletes the todos that are done |
| Bucket | the private bucket `attachments` | `AttachmentService` stores, links and removes a file |
| Accounts | the role `user`, phones of `+33` | `Services.initialize()` initializes the accounts with it, for the sign-in routes a server adds |

## Layout

```text
services/
  example.alchemy/  what the project declares, one file per capability
  lib/src/          the classes marked @Service, one folder per group, and the functions the declarations name
  lib/models/       the models carried by the queue, the cache, the SMS and the family
  lib/gen/          written by scribe generate, never edited by hand
  migrations/       written by scribe db draft
```

## Running the tests

The example takes `fiber_backend_services` from this repository by path, so it always runs on the code next to it.

The tests start the services on the stack defined in `tool/dev/compose.yaml` of `fiber_backend_services`:

- Postgres;
- Valkey, for the cache, the queue and the realtime families;
- SeaweedFS, for the bucket.

The mail and the SMS are caught by their fakes.

```sh
(cd ../.. && docker compose -f tool/dev/compose.yaml up -d --wait)
export DATABASE_TEST_URL='postgres://backend_app:backend@localhost:55432/backend?sslmode=disable'
export VALKEY_TEST_URL='valkey://:backend@localhost:56379'
export S3_TEST_URL='s3://backend:backend-secret@fiber-test?endpoint=http://127.0.0.1:59402'
dart pub get
dart test
```

## Changing the declarations

To change what the project declares:

1. Edit the project in alchemy (`scribe alchemy`), or edit a file of `example.alchemy/`.
2. Run `scribe generate` to write the code again.
3. If a table changed, run `scribe db draft <name>` to draft a migration.
4. Run `scribe generate --check` to check the result.
