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

import 'package:fiber_scribe_services/testing.dart';
import 'package:services_example_services/gen/capabilities/database.dart';
import 'package:services_example_services/models/reminder.dart';
import 'package:services_example_services/models/todo_stats.dart';
import 'package:services_example_services/models/typing.dart';

void main() {
  group('Reminder', () {
    test('reads back what it writes', () {
      // Arrange
      const reminder = Reminder(
        todoId: TodoId('0190a1b2-0000-7000-8000-000000000001'),
        title: 'Call mum',
        email: 'ada@example.com',
        phone: '+33612345678',
      );

      // Act
      final read = Reminder.fromJson(reminder.toJson());

      // Assert
      expect(read.toJson(), reminder.toJson());
    });

    test('refuses a reminder without its todo', () {
      // Act
      Reminder read() => Reminder.fromJson(const {'title': 'Call mum'});

      // Assert
      expect(read, throwsFormatException);
    });
  });

  group('TodoStats', () {
    test('reads back what it writes', () {
      // Arrange
      const stats = TodoStats(todos: 3, done: 1);

      // Act
      final read = TodoStats.fromJson(stats.toJson());

      // Assert
      expect(read.toJson(), {'todos': 3, 'done': 1});
    });

    test('refuses a count that is not a whole number', () {
      // Act
      TodoStats read() => TodoStats.fromJson(const {'todos': '3', 'done': 1});

      // Assert
      expect(read, throwsFormatException);
    });
  });

  group('Typing', () {
    test('reads back what it writes', () {
      // Act
      final read = Typing.fromJson(const Typing(name: 'Ada').toJson());

      // Assert
      expect(read.name, 'Ada');
    });

    test('refuses an event without a name', () {
      // Act
      Typing read() => Typing.fromJson(const {});

      // Assert
      expect(read, throwsFormatException);
    });
  });
}
