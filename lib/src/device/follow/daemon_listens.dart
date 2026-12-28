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

import 'dart:async';

import 'package:flutter/foundation.dart';

/// What the services follow on the device, so that a reset of the services
/// ends it.
///
/// The services start in [run]: a stream of a part or an event of the
/// device listened to from there, and a `Daemon.follow` made from there,
/// add the way to end them with [add], and [cancel] ends them all. A listen
/// made out of the services, such as one of the logs or of a test, is
/// not added and stays.
@internal
final class DaemonListens {
  /// The key of the listens in the zone of the services.
  static final Object _key = Object();

  /// How to end each listen still running. The list is replaced, never
  /// changed, so [cancel] walks it safely.
  List<VoidCallback> _ends = const [];

  /// The listens of the services that run now, `null` out of them.
  static DaemonListens? get current => switch (Zone.current[_key]) {
    final DaemonListens listens => listens,
    _ => null,
  };

  /// Runs [body] in a zone that adds to these listens what it follows on
  /// the device, now and in what it starts.
  Future<void> run(Future<void> Function() body) => runZoned(body, zoneValues: {_key: this});

  /// Keeps [end] until [cancel], or until [remove] once the listen ended
  /// alone.
  void add(VoidCallback end) => _ends = [..._ends, end];

  /// Forgets [end], once its listen was cancelled by its listener.
  void remove(VoidCallback end) => _ends = [
    for (final kept in _ends)
      if (kept != end) kept,
  ];

  /// Ends every listen added since the last call.
  void cancel() {
    final ends = _ends;
    _ends = const [];
    for (final end in ends) {
      end();
    }
  }
}
