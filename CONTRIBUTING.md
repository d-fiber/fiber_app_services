# Contributing

This file explains how a change reaches `main`: its branch, its commits and the checks it passes.

Do not report a vulnerability here. `SECURITY.md` explains how to report it privately.

## Branches and commits

Work lands on `main` through a pull request, merged by squash. The title of the pull request follows Conventional Commits, such as `fix: keep a NaN found in a set`, in 72 characters at most. Each commit follows the same rule. A breaking change is marked with a `!`, such as `feat!: ...`.

To release, bump the version in `pubspec.yaml` and put a section for that version at the top of `CHANGELOG.md`. Once the change is on `main`, the workflow tags `fiber_app_services-v<version>` and publishes it on pub.dev.

## Analysis

Run `bash .github/scripts/analyze.sh .`. Do not run a bare `dart analyze` at the root. A run over several roots, such as the package with its nested example, can drop the diagnostics of the analyzer plugins and still pass (d-fiber/fiber_lint#94). The script avoids this by running one `dart analyze --fatal-infos` per folder and per nested package.

## The checks

Run them from the root of the repository:

```sh
flutter pub get
(cd example/services && flutter pub get)
dart format --page-width 120 --set-exit-if-changed .
bash .github/scripts/analyze.sh .
flutter test
(cd example && flutter test)
(cd example/services && flutter test)
```

### Coverage

The workflow measures the tests of the package and fails below its minimum, `MINIMUM_COVERAGE` in `ci.yml`. The minimum applies only to hand-written code, so the measure leaves out `lib/gen/`.

```sh
flutter test --coverage
awk '/^SF:/ { skip = ($0 ~ /^SF:lib\/gen\//) } !skip' coverage/lcov.info > coverage/handwritten.info
bash .github/scripts/check_coverage.sh coverage/handwritten.info 95
```

### Generated files

The builder writes the `*.g.dart` files of the test scenarios from what it reads now. After a change to the builder, write them again with `dart run test/scenarios/support/<scenario>/generate_<scenario>_services.dart`, then run `dart run fiber_app_services:build` in `example/services`. The generated code is committed and never edited by hand.

### Comments and documentation

Every declaration carries a `///` comment, in prose, that says why to use it, what it does and how to call it.
