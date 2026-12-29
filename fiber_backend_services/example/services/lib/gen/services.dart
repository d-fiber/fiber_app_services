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

// GENERATED CODE - DO NOT MODIFY BY HAND

import 'package:fiber_backend_services/fiber_backend_services.dart' show Observable, ServiceNotRegistrableError;
import 'package:fiber_backend_services/registry.dart' show ServiceDispose, ServiceScope, ServiceSlot, ServicesStartup;
import 'package:services_example_services/gen/project.dart' show projectCapabilities;
import 'package:services_example_services/src/attachments/attachment_service.dart';
import 'package:services_example_services/src/reminders/reminder_service.dart';
import 'package:services_example_services/src/todos/todo_service.dart';

/// Every service of this package, read through one getter each.
///
/// A service is reached by the folder of its file: a service of `lib/src/billing/invoice_service.dart`
/// is read with `Services.billing.invoice`. The getters are ready once `Services.initialize()`
/// completed. `scribe generate` writes this class from the classes marked `@Service()`.
abstract final class Services {
  static final ServiceScope _scope = ServiceScope();

  static final ServiceSlot<AttachmentService> _attachmentsAttachment = _scope.slot();
  static final ServiceSlot<ReminderService> _remindersReminder = _scope.slot();
  static final ServiceSlot<TodoService> _todosTodo = _scope.slot();

  /// Initializes the capabilities of the project, then creates every service, so that each getter is ready to read,
  /// and completes once each `initialize()` completed and the queues and the crons started.
  ///
  /// The server awaits it before it serves, in each of its [isolates], and [dispose] once it stopped serving:
  ///
  /// ```dart
  /// await Services.initialize();
  /// // serve
  /// await Services.dispose();
  /// ```
  ///
  /// The capabilities are initialized from the environment of the process: Valkey and Postgres, then the mail, the SMS, the
  /// storage and the accounts it configures, with the queues, the crons, the roles and the models this package
  /// declares, and the migrations of the folder [migrations], if any. A test that reads only fakes, or services that
  /// read no capability, passes [isInitializingCapabilities] `false`, and needs no variable.
  ///
  /// A service is created after the services it needs, and its `initialize()` completes before anything reads it; the
  /// services that do not need one another start together. A lazy service is created the first time its getter is
  /// read.
  ///
  /// Calling it again gives the future of the first call. When a service throws, from its constructor or its
  /// `initialize()`, the services already started are released and the error is thrown, so that a later call starts again.
  /// Throws a `ServiceAlreadyRegisteredError` when a fake of [register] is already in place of a service.
  static Future<void> initialize({int isolates = 1, String? migrations, bool isInitializingCapabilities = true}) =>
      ServicesStartup.initialize(
        createServices: () => _scope.initialize(_create),
        disposeServices: _scope.dispose,
        capabilities: isInitializingCapabilities ? projectCapabilities(migrations: migrations) : null,
        isolates: isolates,
      );

  static Future<void> _create() async {
    final $attachmentsAttachment = AttachmentServiceImpl();
    final $remindersReminder = ReminderServiceImpl();
    final $todosTodo = TodoServiceImpl();
    _attachmentsAttachment.set(service: $attachmentsAttachment);
    _remindersReminder.set(service: $remindersReminder);
    _todosTodo.set(service: $todosTodo);
  }

  /// Releases every service, the last created first, so that a service can still use the services it needs in its
  /// `dispose()`. The fakes of [register] are released too, and the getters throw until [initialize] runs again.
  ///
  /// It waits for an [initialize] still running, and calling it again while it runs gives the future of the first
  /// call. When a service throws while it releases, the others are still released and the first error is thrown at
  /// the end.
  static Future<void> dispose() => ServicesStartup.dispose(_scope.dispose);

  /// Whether the services are started and ready to read, now and as it changes: `false` before [initialize]
  /// completes, after a failed one, after [dispose], and when only fakes of [register] are there.
  static Observable<bool> get isInitialized => ServicesStartup.isInitialized;

  /// Puts [service] in place of the service read as [T], so that a test reads a fake through the same
  /// getter as the server; [dispose], when given, runs on [Services.dispose].
  ///
  /// ```dart
  /// Services.register<AttachmentService>(service: FakeAttachmentService());
  /// addTearDown(Services.dispose);
  /// ```
  ///
  /// Throws a [ServiceNotRegistrableError] when no service is read as [T], and a
  /// `ServiceAlreadyRegisteredError` when the service read as [T] is already there.
  static void register<T extends Object>({required T service, ServiceDispose? dispose}) {
    if (T == AttachmentService) {
      _attachmentsAttachment.set(service: service as AttachmentService, dispose: dispose);
      return;
    }
    if (T == ReminderService) {
      _remindersReminder.set(service: service as ReminderService, dispose: dispose);
      return;
    }
    if (T == TodoService) {
      _todosTodo.set(service: service as TodoService, dispose: dispose);
      return;
    }
    throw ServiceNotRegistrableError(T);
  }

  /// The services in the folder `attachments`.
  static const AttachmentsServices attachments = AttachmentsServices._();

  /// The services in the folder `reminders`.
  static const RemindersServices reminders = RemindersServices._();

  /// The services in the folder `todos`.
  static const TodosServices todos = TodosServices._();
}

/// The services in the folder `attachments`.
final class AttachmentsServices {
  const AttachmentsServices._();

  /// The [AttachmentService] of this package, an instance of [AttachmentServiceImpl] created by `Services.initialize()`.
  ///
  /// Throws a `NotInitializedError` when read before `Services.initialize()`.
  AttachmentService get attachment => Services._attachmentsAttachment.service;
}

/// The services in the folder `reminders`.
final class RemindersServices {
  const RemindersServices._();

  /// The [ReminderService] of this package, an instance of [ReminderServiceImpl] created by `Services.initialize()`.
  ///
  /// Throws a `NotInitializedError` when read before `Services.initialize()`.
  ReminderService get reminder => Services._remindersReminder.service;
}

/// The services in the folder `todos`.
final class TodosServices {
  const TodosServices._();

  /// The [TodoService] of this package, an instance of [TodoServiceImpl] created by `Services.initialize()`.
  ///
  /// Throws a `NotInitializedError` when read before `Services.initialize()`.
  TodoService get todo => Services._todosTodo.service;
}
