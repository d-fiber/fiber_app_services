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

import 'package:fiber_app_services/src/device/daemon.dart';
import 'package:fiber_app_services/src/events/events_writer.dart';
import 'package:fiber_app_services/src/jobs/access/writing/jobs_writer.dart';
import 'package:fiber_app_services/src/permissions/parts/permission_part.dart';
import 'package:fiber_app_services/src/permissions/permissions.dart';
import 'package:fiber_core_services/fiber_core_services.dart';
import 'package:fiber_log/fiber_log.dart';
import 'package:fiber_services_analytika/fiber_services_analytika.dart';

/// The tools every service of an app uses: [log], [analytika], [jobs],
/// [events], [daemon] and [permissions].
///
/// A service reads them as its own members, without `this.`, since it
/// extends `ServiceImpl`:
///
/// ```dart
/// @Service()
/// final class CartServiceImpl extends ServiceImpl implements CartService {
///   @override
///   Future<void> initialize() async => log.info(message: 'Cart ready.');
/// }
/// ```
extension ServiceToolsExtension on ServiceImpl {
  /// Writes to the logs of the app from this service:
  ///
  /// ```dart
  /// log.info(message: 'Cart synced.', tag: AppTags.sync, data: {'items': 3});
  /// log.error(message: 'Sync failed.', error: error, stackTrace: stackTrace);
  /// ```
  ///
  /// An entry written before the logs are started, as in a test that creates
  /// the services alone, is kept until they are.
  LogWriter get log => const LogWriter();

  /// Records to the analytics of the app what only this service knows: the
  /// events of its `@Analytics` group, the errors it shows and its retries,
  /// and reads their counts.
  ///
  /// ```dart
  /// @Analytics(tag: 'payment')
  /// abstract final class PaymentAnalytics {
  ///   @Track()
  ///   void succeeded({required int amountCents, required PaymentMethod method});
  /// }
  ///
  /// analytika.payment.succeeded(amountCents: 1200, method: PaymentMethod.card);
  /// analytika.errorShown(AppIds.syncFailed);
  /// final paidOnce = analytika.payment.succeeded.count.value > 0;
  /// ```
  ///
  /// The build writes the event `payment_succeeded`, with the fields
  /// `amount_cents` and `method`, in the part of the file under
  /// `lib/gen/analytika/`.
  ///
  /// Nothing is recorded while no service called
  /// `Analytika.initialize(device: const DaemonAnalytikaDevice())`.
  AnalytikaWriter get analytika => const AnalytikaWriter();

  /// Adds the jobs of this file to the queue, and reads, cancels or retries
  /// any job by its id.
  ///
  /// The builder writes a member per `@Job` class of the file, under its
  /// folders as for `Services`:
  ///
  /// ```dart
  /// // lib/src/backup/backup_service.dart
  /// final compress = await jobs.backup.compressBackup.add(task: CompressBackup(name));
  /// await jobs.backup.uploadBackup.add(task: UploadBackup('$name.gz'), after: [compress]);
  /// ```
  ///
  /// A periodic job is added by the queue alone, so its member has no
  /// `add`. A service reads and changes the jobs here, never through
  /// `Jobs`, which the screens only read.
  JobsWriter get jobs => const JobsWriter();

  /// The events of the services: a service sends those of its own file
  /// and listens to those of any service.
  ///
  /// The builder writes a member per `@Event` class, under the folders of
  /// its file, as for `Services`:
  ///
  /// ```dart
  /// events.payments.paymentSucceeded.send(PaymentSucceeded(orderId: orderId, amountCents: amountCents));
  ///
  /// events.payments.paymentSucceeded.listen((paymentSucceeded) => _paidOrders.add(paymentSucceeded.orderId));
  /// ```
  ///
  /// A service listens once, from its `initialize()`, and keeps the listen in no
  /// field: the listens are closed when the services stop. The app neither
  /// sends nor listens to the events.
  EventsWriter get events => const EventsWriter();

  /// The device this app runs on: network, battery, memory, window and the
  /// other parts of [Daemon].
  ///
  /// It is the one way to the device in a Fiber app: the device is read by
  /// the native code of fiber_app_services, and the app has no access to it. A screen that shows the network gets it from a service, which
  /// reads it here and hands out what the screen needs. The types of the
  /// device, such as `DeviceNetwork`, `NetworkKind` or `BatteryState`, come
  /// with `package:fiber_app_services/fiber_app_services.dart`.
  ///
  /// Each part is an `Observable`: `value` is the last state known, `stream`
  /// follows each change, and `read()` asks the device now.
  ///
  /// ```dart
  /// Stream<bool> get canSync => daemon.network.stream
  ///     .map((network) => network.isOnline && network.isMetered != true);
  ///
  /// final battery = await daemon.battery.read();
  /// ```
  ///
  /// A test sets what the device reports with
  /// `Daemon.instance.debugOverride`, which this getter reads.
  Daemon get daemon => Daemon.instance;

  /// The permissions of the app: camera, location, photos, notifications
  /// and the other members of [Permissions].
  ///
  /// Using a member here is the whole declaration: the build finds each
  /// `permissions.<member>` with its options, and `fiber build` writes the
  /// native files. The reason the system shows is the row
  /// `permissions;<member>_reason` of the strings of the app, such as
  /// `permissions;camera_reason`; the screen shows the same row before it
  /// asks, when [PermissionPart.isRationaleNeeded] is true.
  ///
  /// ```dart
  /// late final Observable<CameraAccess> cameraAccess = permissions.camera.status.map(accessOf);
  ///
  /// Future<void> allowCamera() => permissions.camera.request();
  /// ```
  ///
  /// Read it as `permissions.<member>`, never kept in a variable or passed
  /// along, and give the options of `request` as constants: the build reads
  /// them. A test sets the answers of the user with `bed.permissions`.
  Permissions get permissions => Permissions.instance;
}
