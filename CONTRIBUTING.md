# Contributing

This file explains how a change reaches `main`: its branch, its commits and the checks it passes. It also explains how to run the checks of each package.

Do not report a vulnerability here. `SECURITY.md` explains how to report it privately.

## Branches and commits

Work lands on `main` through a pull request, merged by squash. The title of the pull request follows Conventional Commits, such as `fix: keep a NaN found in a set`, in 72 characters at most. Each commit follows the same rule. A breaking change is marked with a `!`, such as `feat!: ...`.

Each package lives in a folder named after its side, while its `pubspec.yaml` keeps the full name: `app/` holds `fiber_app_services` and `backend/` holds `fiber_backend_services`. The scripts and workflows find a package from the name in its `pubspec.yaml`, never from its folder.

To release a package, bump the version in its `pubspec.yaml` and put a section for that version at the top of its `CHANGELOG.md`.

- `fiber_app_services` (`app/`): once the change is on `main`, the workflow tags `fiber_app_services-v<version>` and publishes it on pub.dev.
- `fiber_backend_services` (`backend/`): the package is not on pub.dev (`publish_to: none`). Its tag, `fiber_backend_services-v<version>`, is pushed by hand.

## The license header

Every Dart file of `fiber_backend_services` starts with the license header of Fiber, copied verbatim from `.github/header.txt` and followed by an empty line. Run `bash .github/scripts/check_headers.sh backend` to check it. YAML and JSON files carry no comment.

## Analysis

Run `bash .github/scripts/analyze.sh <package>`. Do not run a bare `dart analyze` at the root of a package. A run over several roots, such as a package with a nested example, can drop the diagnostics of the analyzer plugins and still pass (d-fiber/fiber_lint#94). The script avoids this by running one `dart analyze --fatal-infos` per folder and per nested package.

## fiber_backend_services (backend/)

Some of the tests reach Postgres, Valkey, an SMTP server, S3, Cloud Storage, SQS and Pub/Sub. To start them, run `docker compose -f tool/dev/compose.yaml up -d --wait` in `backend/`. The workflow `ci.yml` starts the same stack. The tests read the addresses from these variables:

```sh
export DATABASE_TEST_URL='postgres://backend_app:backend@localhost:55432/backend?sslmode=disable'
export VALKEY_TEST_URL='valkey://:backend@localhost:56379'
export SQS_TEST_URL='sqs://us-east-1?endpoint=http://localhost:59400&create=true'
export PUBSUB_TEST_URL='pubsub://fiber-test?emulator=localhost:59401&create=true'
export S3_TEST_URL='s3://backend:backend-secret@fiber-test?endpoint=http://127.0.0.1:59402'
export GCS_TEST_URL='gs://fiber-test?emulator=127.0.0.1:59403'
export SMTP_TEST_URL='smtp://tester:secret@localhost:59425'
export MAILPIT_TEST_URL='http://127.0.0.1:59426'
```

Then run the checks from the root of the repository:

```sh
(cd backend && dart pub get)
(cd backend/example/services && dart pub get)
dart format --page-width 120 --set-exit-if-changed backend
bash .github/scripts/analyze.sh backend
bash .github/scripts/check_headers.sh backend
bash .github/scripts/check_prebuilt.sh backend
(cd backend && dart test)
(cd backend/example/services && dart test)
```

`dart_test.yaml` runs the tests of the package one suite at a time, each compiled from source by the VM (`compilers: [source]`). The default compiler keeps one incremental compiler for every suite, and it reuses the binding of the engine compiled for an earlier suite without the variants that a later suite needs to pass typed data to a leaf call, so that suite fails with `No top-level method '#engineRespond#PTT'`. Each suite reads `.dart_tool/native_assets.yaml` when it starts, and every `dart run` or `dart test` in the package points that file at a copy of the engine it deletes when it exits. So run one `dart test` at a time in the package, and a test that needs a program of its own builds it with `buildExecutable` (`test/src/support/executable.dart`) rather than starting `dart run`.

### Coverage

The workflow measures the tests of the package and fails below its minimum, `MINIMUM_COVERAGE` in `ci.yml`. The minimum applies only to hand-written code, so the measure leaves out the `gen/` folders and the `*.g.dart` files.

- `coverage/lcov.info` holds every line.
- `coverage/handwritten.info` holds the hand-written lines.

To measure it locally:

```sh
cd backend
dart test --coverage-path=coverage/lcov.info --coverage-package=fiber_backend_services
awk '/^SF:/ { skip = ($0 ~ /\/gen\// || $0 ~ /\.g\.dart$/) } !skip' coverage/lcov.info > coverage/handwritten.info
bash ../.github/scripts/check_coverage.sh coverage/handwritten.info 90
```

### The engine

The package carries the compiled engine of scribe for five targets, in `native/prebuilt/<target>/`. Each target has a `manifest.json` with the library's size, its sha256, and the `fiber_scribe_core` commit it was built from.

- The build hook, `hook/build.dart`, gives the Dart build the library for the target, after checking it against its manifest.
- `check_prebuilt.sh` checks every library against its manifest.
- `native/ops.json` is the contract of the operations that the binding calls.

You can instead build the engine from a checkout of `fiber_scribe_core`, which needs cargo. Set the checkout's path in the `pubspec.yaml` of the package that runs the build:

```yaml
hooks:
  user_defines:
    fiber_backend_services:
      source: ../../core
```

### Generated data

The languages of the mail and the time zones of the crons are generated from data. To regenerate `mail_language.g.dart` and `time_zone.g.dart`, run `dart run tool/generate_languages.dart` and `dart run tool/generate_time_zones.dart`.

### The example

`example/services` is the `services/` package of a scribe project. It takes `fiber_backend_services` by path. Its declarations are in `example.alchemy/`. The code that `scribe generate` writes in `lib/gen/` is committed and never edited by hand.

When a change alters what a project sees, update the example in the same pull request. The workflow analyzes and tests it.

### Comments and documentation

Every declaration carries a `///` comment, in prose, that says why to use it, what it does and how to call it. Test files carry none.
