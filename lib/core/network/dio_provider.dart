import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:liaison_officer/core/config/api_config.dart';
import 'package:liaison_officer/core/services/lo_firebase_monitor.dart';
import 'package:liaison_officer/core/network/api_error_message.dart';
import 'package:liaison_officer/core/network/api_exception.dart';
import 'package:liaison_officer/core/network/certificate_pinning.dart';
import 'package:liaison_officer/core/network/user_message.dart';
import 'package:liaison_officer/core/services/device_attestation_reporter.dart';
import 'package:liaison_officer/core/session/session_store.dart';

/// Shared Dio client for CAP.
///
/// Corporate proxy tip: set `NO_PROXY=35.244.48.209` (or `*`) when calling
/// the CAP host so the WSA does not require proxy auth for this IP.
Dio createDio({
  String? accessToken,
  String? baseUrl,
  bool attachSession = true,
}) {
  final dio = Dio(
    BaseOptions(
      baseUrl: baseUrl ?? ApiConfig.baseUrl,
      connectTimeout: ApiConfig.connectTimeout,
      receiveTimeout: ApiConfig.receiveTimeout,
      headers: const {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
    ),
  );

  applyCertificatePinning(dio);
  dio.interceptors.add(LoHttpPerformanceInterceptor());
  dio.interceptors.add(DeviceProofInterceptor(dio));
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        if (attachSession) {
          final token = accessToken ?? SessionStore.current?.accessToken;
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          }
        }
        handler.next(options);
      },
      onError: (error, handler) {
        final status = error.response?.statusCode;
        if (kDebugMode) {
          debugPrint(
            'HTTP ${error.requestOptions.method} ${error.requestOptions.uri} '
            'failed: ${status ?? error.type.name}',
          );
        }
        // Only a readable 4xx text from the server ("Invalid OTP") is for the
        // user. A 5xx text describes our systems, so it is never shown.
        final fromServer = _messageFromBody(error.response?.data);
        final String message;
        if (status == null) {
          message = noResponseMessage(error) ?? genericErrorMessage;
        } else if (status < 500 &&
            fromServer != null &&
            isUserReadable(fromServer)) {
          message = fromServer;
        } else {
          message = _messageForStatus(status);
        }
        handler.reject(
          DioException(
            requestOptions: error.requestOptions,
            response: error.response,
            type: error.type,
            error: ApiException(message, statusCode: status),
            message: message,
          ),
        );
      },
    ),
  );

  return dio;
}

String _messageForStatus(int status) {
  if (status == 502 || status == 503 || status == 504) {
    return serverUnavailableMessage;
  }
  if (status == 401 || status == 403) {
    return 'Your session has expired or you do not have access. Please sign in again.';
  }
  if (status == 404) {
    return 'This service is not available right now. Please try again later.';
  }
  return genericErrorMessage;
}

String? _messageFromBody(Object? data) {
  if (data is Map) {
    final message = data['message']?.toString().trim() ?? '';
    return message.isEmpty ? null : message;
  }
  if (data is String) {
    final trimmed = data.trim();
    if (trimmed.startsWith('{')) {
      try {
        return _messageFromBody(jsonDecode(trimmed));
      } catch (_) {
        return trimmed.isEmpty ? null : trimmed;
      }
    }
    return trimmed.isEmpty ? null : trimmed;
  }
  if (data is List<int> && data.isNotEmpty) {
    try {
      return _messageFromBody(utf8.decode(data));
    } catch (_) {
      return null;
    }
  }
  return null;
}
