import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liaison_officer/core/network/api_error_message.dart';
import 'package:liaison_officer/core/network/api_exception.dart';
import 'package:liaison_officer/core/network/dio_provider.dart';
import 'package:liaison_officer/core/network/user_message.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.status, this.message);

  final int status;
  final String message;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    jsonEncode({'success': false, 'message': message}),
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  void close({bool force = false}) {}
}

Future<String> _shown(int status, String message) async {
  final dio = createDio(baseUrl: 'https://example.test', attachSession: false)
    ..httpClientAdapter = _Adapter(status, message);
  try {
    await dio.get<Object?>('/x');
  } catch (e) {
    return apiErrorMessage(e);
  }
  fail('Expected an error');
}

void main() {
  const technical = [
    'java.lang.NullPointerException: Cannot invoke "User.getId()"',
    'could not execute statement; SQL [n/a]; constraint [uk_email]',
    'duplicate key value violates unique constraint "uk_email"',
    'JSON parse error: Cannot deserialize value of type `java.util.UUID`',
    'SocketException: Failed host lookup: aeroindia.gov.in (OS Error: 7)',
    'HandshakeException: Handshake error in client',
    'Connection refused: 10.1.2.3',
    'I/O error on GET request for "http://aide-service:8085/x"',
    "type 'Null' is not a subtype of type 'String'",
    'The request connection took longer than 0:00:25.000000 and it was aborted.',
    'This exception was thrown because the response has a status code of 418',
    'Error-012',
    '<html><body>502</body></html>',
  ];
  const plain = [
    'Invalid OTP',
    'Invalid CAPTCHA. Please try again.',
    'No account found for a.user@gmail.com. Please contact support.',
    'Arrival time must be after departure time (10:30).',
    'File is larger than 5 MB',
    'Too many attempts. Try again after 15 minutes.',
  ];

  test('technical server text is never shown', () async {
    for (final t in technical) {
      expect(await _shown(400, t), genericErrorMessage, reason: t);
      expect(apiErrorMessage(ApiException(t)), genericErrorMessage, reason: t);
    }
  });

  test('useful server messages are kept', () async {
    for (final t in plain) {
      expect(await _shown(400, t), t);
    }
    expect(await _shown(400, 'genderId: Gender is required'), 'Gender is required');
    expect(await _shown(400, 'addTask.items[0].name: Name is required'), 'Name is required');
    expect(
      await _shown(400, 'title: Title is required, body: Comment is required'),
      'Title is required, Comment is required',
    );
  });

  test('a 5xx answer never shows the server text', () async {
    expect(await _shown(500, 'Pool exhausted on node 3'), genericErrorMessage);
    expect(await _shown(503, 'Pool exhausted'), serverUnavailableMessage);
  });

  test('app errors show only the fallback', () {
    for (final e in <Object>[
      StateError('LoOfflineStore.init() was not called'),
      const FormatException('Unexpected character'),
      TypeError(),
      'channel error',
    ]) {
      expect(apiErrorMessage(e), genericErrorMessage);
      expect(apiErrorMessage(e, fallback: 'Unable to save.'), 'Unable to save.');
    }
  });
}
