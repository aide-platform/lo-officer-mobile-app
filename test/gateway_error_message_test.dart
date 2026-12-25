import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liaison_officer/core/network/api_error_message.dart';
import 'package:liaison_officer/core/network/dio_provider.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.status, this.body);

  final int status;
  final String body;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    body,
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  void close({bool force = false}) {}
}

/// The text the user sees when the server answers [status] with [message].
Future<String> _shown(int status, String message) async {
  final dio = createDio(baseUrl: 'https://example.test', attachSession: false)
    ..httpClientAdapter = _FakeAdapter(
      status,
      '{"code":$status,"message":"$message"}',
    );
  try {
    await dio.get<Object?>('/x');
  } catch (e) {
    return apiErrorMessage(e);
  }
  fail('Expected an error for status $status');
}

void main() {
  const unavailable =
      'The service is temporarily unavailable. Please try again in a minute.';
  const signIn =
      'Your session has expired or you do not have access. Please sign in again.';

  test('gateway 503 code becomes a readable message', () async {
    expect(await _shown(503, 'Error-012'), unavailable);
  });

  test('gateway 401 and 403 codes ask the user to sign in', () async {
    for (final code in ['Error-001', 'Error-005', 'Error-006', 'Error-007']) {
      expect(await _shown(401, code), signIn, reason: code);
    }
    expect(await _shown(403, 'Error-011'), signIn);
  });

  test('closed session (aide-service 401) asks the user to sign in', () async {
    expect(
      await _shown(
        401,
        'Unauthorized: Full authentication is required to access this resource',
      ),
      signIn,
    );
  });

  test('real server messages are kept', () async {
    expect(await _shown(400, 'Invalid OTP'), 'Invalid OTP');
    expect(await _shown(400, 'Error-prone input'), 'Error-prone input');
  });
}
