<h1 align="center">fiber_services</h1>

<p align="center">
  <strong>The services of Fiber, for the app and for the server.</strong>
</p>

<p align="center">
  <a href="https://github.com/d-fiber/fiber_services/actions/workflows/ci.yml"><img src="https://github.com/d-fiber/fiber_services/actions/workflows/ci.yml/badge.svg?branch=main" alt="CI"></a>
  <a href="https://github.com/d-fiber/fiber_services/blob/main/LICENSE"><img src="https://img.shields.io/badge/license-proprietary-lightgrey.svg" alt="License"></a>
</p>

This repository holds the packages that turn your `@Service` classes into services, one folder per package.

| Package | What it is for |
| --- | --- |
| [fiber_app_services](fiber_app_services) | The services side of a Fiber app: services built from their classes, typed preferences, a persistent job queue and the device. |
| [fiber_backend_services](fiber_backend_services) | The server of a scribe project: the routes, the services and the capabilities they read, served by the compiled engine it carries. Taken by git, at a tag. |

Each package has its own `pubspec.yaml`, `CHANGELOG.md` and tags, named `<package>-v<version>`, such as `fiber_services-v12.0.1`.

[CONTRIBUTING.md](CONTRIBUTING.md) explains how to run the checks of `fiber_backend_services` and the services its tests reach.

## License

Copyright (C) 2026 Fiber. All rights reserved. The terms are in [LICENSE](LICENSE).
