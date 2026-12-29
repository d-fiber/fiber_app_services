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

/// What a route of `backend/lib/` receives and answers, and what composes routes
/// into a server: the request and the response, the context, the classes
/// of a route (`Get`, `Post`, ... `Subscription`) and their `Result`, the
/// router, the middleware, the authentication, the WebSockets, the
/// per-request scope and `serve`.
///
/// ```dart
/// import 'package:fiber_backend_services/http.dart';
///
/// class Welcome extends Get<void> {
///   @override
///   Future<Result> call(RequestContext<void> context) async =>
///       const Ok(value: 'Welcome!');
/// }
/// ```
library;

export 'package:fiber_backend_services/src/http/auth/authentication.dart'
    show Applies, basicAuthentication, bearerAuthentication, cookieAuthentication;
export 'package:fiber_backend_services/src/http/endpoints/allowed_caller.dart' show AllowedCaller;
export 'package:fiber_backend_services/src/http/endpoints/webhook/webhook_signature.dart' show WebhookSignature;
export 'package:fiber_backend_services/src/http/messages/forms.dart' show FormData, UploadedFile;
export 'package:fiber_backend_services/src/http/messages/method.dart' show HttpMethod;
export 'package:fiber_backend_services/src/http/middleware/provider.dart' show provider;
export 'package:fiber_backend_services/src/http/middleware/request_scope_middleware.dart' show requestScope;
export 'package:fiber_backend_services/src/http/routing/pipeline.dart'
    show Handler, HandlerExtension, Middleware, Pipeline;
export 'package:fiber_backend_services/src/http/runtime.dart'
    show
        Delete,
        Endpoint,
        Endpoints,
        Failure,
        Get,
        Head,
        Internal,
        Ok,
        Options,
        Pagination,
        PaginationContext,
        Patch,
        Post,
        Put,
        ReceiveContext,
        ReceivedFile,
        Request,
        RequestContext,
        Response,
        Result,
        RouteTable,
        ScribeRoute,
        SendContext,
        Subscription,
        Upload,
        UploadContext,
        UploadStartContext,
        Webhook,
        defaultRequestDeadline,
        requestLogger,
        serve;
export 'package:fiber_backend_services/src/http/web_socket/route_socket.dart' show RouteSocket;
export 'package:fiber_backend_services/src/http/web_socket/upgrade.dart' show webSocketHandler;
export 'package:fiber_backend_services/src/server/live_reload.dart' show hotReload;
export 'package:fiber_backend_services/src/server/scribe_server.dart' show ScribeServer;
export 'package:fiber_backend_services/src/server/server_mode.dart' show DevelopmentMode, ProductionMode, ServerMode;
export 'package:fiber_backend_services/src/server/shutdown.dart' show shutDownOnSignal;
