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

/// The members the code that `scribe generate` writes calls on the tables,
/// their sessions and their queries, past what a route reads.
///
/// It is for generated code: the generated `gen/database.dart` of a project
/// imports it beside `fiber_backend_services.dart`, and writes over its
/// members the typed `unscoped(system)`, `transferTo(owner, system)`,
/// `updateIfUnchanged(row, values)` and `deleteIfUnchanged(row)` that a
/// route calls. A route does not import it.
///
/// ```dart
/// import 'package:fiber_backend_services/fiber_backend_services.dart';
/// import 'package:fiber_backend_services/generated.dart';
/// ```
library;

export 'package:fiber_backend_services/src/database/table/query/query.dart' show GeneratedFilteredQueryExtension;
export 'package:fiber_backend_services/src/database/table/session/table_session.dart'
    show GeneratedTableClientExtension, GeneratedTableSessionExtension;
