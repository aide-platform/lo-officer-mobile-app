import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liaison_officer/core/auth/data/repositories/dio_auth_repository.dart';
import 'package:liaison_officer/core/network/dio_provider.dart';

class _NoAnswerAdapter implements HttpClientAdapter {
  _NoAnswerAdapter(this.type);

  final DioExceptionType type;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => throw DioException(
    requestOptions: options,
    type: type,
    message: 'try raising the RequestOptions.connectTimeout',
  );

  @override
  void close({bool force = false}) {}
}

DioAuthRepository _repository(DioExceptionType type) => DioAuthRepository(
  dio: createDio(baseUrl: 'https://example.test', attachSession: false)
    ..httpClientAdapter = _NoAnswerAdapter(type),
);

void main() {
  const unreachable =
      'Could not connect. Check your internet connection and try again.';
  const slow = 'This is taking longer than usual. Please try again.';

  for (final (type, expected) in [
    (DioExceptionType.connectionTimeout, unreachable),
    (DioExceptionType.connectionError, unreachable),
    (DioExceptionType.unknown, unreachable),
    (DioExceptionType.receiveTimeout, slow),
    (DioExceptionType.sendTimeout, slow),
  ]) {
    test('sign-in shows plain text on ${type.name}', () async {
      final repository = _repository(type);
      final captcha = await repository.fetchCaptcha();
      final otp = await repository.requestOtp(
        email: 'a@example.test',
        captchaId: '1',
        captchaAnswer: 'x',
      );
      final verify = await repository.verifyOtp(
        email: 'a@example.test',
        otp: '000000',
      );
      expect(captcha.message, expected);
      expect(otp.message, expected);
      expect(verify.message, expected);
    });
  }
}
