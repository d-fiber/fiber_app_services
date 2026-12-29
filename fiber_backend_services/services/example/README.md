# services_example

A scribe project that shows `fiber_scribe_services` at work: a small todo list whose services read every capability of the package. It was created with `scribe create`, its capabilities are declared in `example.alchemy/`, and `scribe generate` wrote `services/lib/gen/`.

| Capability | Declared as | Used by |
| --- | --- | --- |
| Database | the table `todos`, with realtime | `TodoService` adds, completes and lists the todos |
| Realtime | the family `typing` | `TodoService.type` tells who is typing on a todo |
| Cache | the cache `stats`, kept a minute | `TodoService.stats` counts the todos once a minute |
| Queue | the queue `reminders`, handled by `deliverReminder` | `ReminderService.remind` pushes a reminder |
| Mail | the email `reminder` | `deliverReminder` mails the reminder |
| SMS | the SMS `reminder` | `deliverReminder` texts the reminder |
| Cron | the cron `purgeDone`, every night at three | `purgeDone` deletes the todos done |
| Bucket | the private bucket `attachments` | `AttachmentService` stores, links and removes a file |
| Accounts | the role `user`, phones of `+33` | `Services.initialize()` initializes the accounts with it, for the sign-in routes a server adds |

`backend/` is the server: `GET /todos` and `GET /todos/stats` read `Services.todos.todo`. `services/` holds the services, the models, the functions the declarations name and the migrations.

## Layout

```text
example/
  example.alchemy/      what the project declares, one file per capability
  backend/lib/          one file per path
  services/lib/src/     the classes marked @Service, one folder per group
  services/lib/models/  the models the queue, the cache, the SMS and the family carry
  services/lib/gen/     written by scribe generate, never edited by hand
  services/migrations/  written by scribe db draft
```

## Running the tests

The example takes `fiber_scribe_services` from this repository, by path, so it always runs on the code next to it. The tests of `services/` start the services on the stack of `dev/compose.yaml`: Postgres, Valkey for the cache, the queue and the realtime families, and SeaweedFS for the bucket. The mail and the SMS are caught by their fakes.

```sh
docker compose -f dev/compose.yaml up -d --wait
export DATABASE_TEST_URL='postgres://backend_app:backend@localhost:55432/backend?sslmode=disable'
export VALKEY_TEST_URL='valkey://:backend@localhost:56379'
export S3_TEST_URL='s3://backend:backend-secret@fiber-test?endpoint=http://127.0.0.1:59402'
cd example
dart pub get
dart analyze --fatal-infos
(cd backend && dart test)
(cd services && dart test)
```

## Changing the declarations

Edit the project in alchemy (`scribe alchemy`), or a file of `example.alchemy/`, then write the code again and check it:

```sh
scribe generate
scribe db draft <name>
scribe generate --check
```
