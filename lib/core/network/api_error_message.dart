import 'package:dio/dio.dart';
import 'package:liaison_officer/core/network/api_exception.dart';
import 'package:liaison_officer/core/network/user_message.dart';

/// The text a screen may show for [error].
///
/// Only messages written for people get through: our own [ApiException] texts
/// and readable server validation messages such as "Invalid OTP". Everything
/// else becomes [fallback]; the details are only in the debug log.
String apiErrorMessage(Object error, {String fallback = genericErrorMessage}) {
  if (error is DioException) {
    final noResponse = noResponseMessage(error);
    if (noResponse != null) return noResponse;
    final inner = error.error;
    return inner is ApiException ? _readable(inner.message, fallback) : fallback;
  }
  if (error is ApiException) return _readable(error.message, fallback);
  return fallback;
}

/// Text for a request that got no answer, or null when there was an answer.
String? noResponseMessage(DioException error) {
  if (error.response != null) return null;
  switch (error.type) {
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.connectionError:
    case DioExceptionType.unknown:
      return unreachableMessage;
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
      return slowServerMessage;
    default:
      return null;
  }
}

String _readable(String message, String fallback) {
  // Check before removing prefixes: "SomeException: text" must not pass.
  if (!isUserReadable(message)) return fallback;
  // "genderId: Gender is required" → "Gender is required", also in a list.
  final text = message
      .trim()
      .replaceAllMapped(
        RegExp(r'(^|, )[A-Za-z0-9_.\[\]]+\s*:\s+(?=\S)'),
        (m) => m[1]!,
      )
      .trim();
  return text.isEmpty ? fallback : text;
}
