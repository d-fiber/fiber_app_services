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

part of '../server.dart';

/// What a call on a request comes to, as `engine_host::Status` numbers it.
enum EngineStatus {
  /// Done.
  ok,

  /// The response or the socket holds as many chunks or messages as it
  /// may.
  full,

  /// The client is gone, or the socket closed.
  closed,

  /// No request has this number, or it was answered already.
  unknown,

  /// The bytes of the call cannot be read.
  invalid,

  /// The engine no longer waits for this answer: its deadline answered
  /// 503, or the client went away.
  late;

  /// The status the engine returned as [code].
  static EngineStatus of(int code) => code >= 0 && code < values.length ? values[code] : invalid;
}

/// What [EngineRequest.bound] did with the bound a route set on its body.
enum BodyBound {
  /// The body is read within the bound of its engine route, as tight as
  /// the one asked or tighter: a body past it fails with
  /// [BodyErrorReason.tooLarge] as the route refuses it.
  kept,

  /// The body is read within the bound asked, tighter than the one of its
  /// engine route: a body past it fails with [BodyErrorReason.tooLarge],
  /// which the code that set the bound answers as its own refusal.
  tightened,

  /// The body is already past the bound asked, by the length it declares
  /// or by the bytes that came with the request; nothing of it was read.
  tooLarge,

  /// The body cannot be bounded any more: a read of it started, or the
  /// request was answered or its worker closed.
  unknown;

  /// The bound the engine returned as [code].
  static BodyBound of(int code) => code >= 0 && code < 3 ? values[code] : unknown;
}
