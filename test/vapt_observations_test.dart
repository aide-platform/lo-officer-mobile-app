import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liaison_officer/core/auth/data/repositories/dio_auth_repository.dart';
import 'package:liaison_officer/core/utils/plain_text_rule.dart';
import 'package:liaison_officer/features/liaison_officer/presentation/screens/lo/lo_profile_screen.dart';

class _Recorder implements HttpClientAdapter {
  final bodies = <String, Map<String, dynamic>>{};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    bodies[options.path] = Map<String, dynamic>.from(options.data as Map);
    return ResponseBody.fromString(
      jsonEncode({
        'success': true,
        'data': {'loginTicket': 'ticket-1'},
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('the CAPTCHA ticket is sent back on resend and verify', () async {
    final server = _Recorder();
    final repository = DioAuthRepository(
      dio: Dio(BaseOptions(baseUrl: 'https://example.com'))
        ..httpClientAdapter = server,
    );

    final sent = await repository.requestOtp(
      email: 'lo@example.com',
      captchaId: 'id',
      captchaAnswer: 'ABCDEF',
    );
    expect(sent.loginTicket, 'ticket-1');

    await repository.resendOtp(
      email: 'lo@example.com',
      loginTicket: sent.loginTicket,
    );
    await repository.verifyOtp(
      email: 'lo@example.com',
      otp: '000000',
      loginTicket: sent.loginTicket,
    );
    expect(server.bodies['/api/auth/resend-otp']!['loginTicket'], 'ticket-1');
    expect(server.bodies['/api/auth/verify-otp']!['loginTicket'], 'ticket-1');

    // A server without tickets: the field is left out, not sent as null.
    await repository.resendOtp(email: 'lo@example.com');
    expect(
      server.bodies['/api/auth/resend-otp']!.containsKey('loginTicket'),
      isFalse,
    );
  });

  test('free text allows normal writing and refuses markup', () {
    for (final ok in [
      '',
      'Reached Gate #4, call me @ 10:30 (urgent)!',
      "It's 50% done - \"ok\" & closed; see A/B_1?",
      'प्रतिनिधि पहुँच गए हैं।',
      'Don\u2019t wait \u2014 delayed\u2026',
      'Fee \u20B9500\nSecond line',
      'Done \u{1F44D}\u{1F3FD} \u2764\uFE0F',
    ]) {
      expect(plainTextError(ok, 'Remarks'), isNull, reason: ok);
    }
    for (final bad in ['<script>', '{{7*7}}', r'${x}', 'a|b', '`id`', r'x\y', '[x]']) {
      expect(plainTextError(bad, 'Remarks'), isNotNull, reason: bad);
    }
  });

  test('the year message says what is wrong', () {
    final now = DateTime(2026, 12, 31);
    String? error(String v) => LoProfileScreen.experienceYearError(v, now: now);
    expect(error('2026'), isNull);
    expect(error('1990'), isNull);
    expect(error('2027'), 'Year cannot be later than 2026.');
    expect(error('1989'), 'Year cannot be earlier than 1990.');
    expect(error('26'), 'Enter a 4-digit year.');
    expect(error(''), 'Year is required.');
  });

  test('a masked Aadhaar from the server is accepted as unchanged', () {
    expect(LoProfileScreen.aadhaarError('XXXXXXXX9012'), isNull);
    expect(LoProfileScreen.aadhaarError('123456789012'), isNull);
    expect(LoProfileScreen.aadhaarError('9012'), isNotNull);
  });

  test('unused permissions stay out and storage has no weak cipher', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    for (final name in [
      'android.permission.SCHEDULE_EXACT_ALARM',
      'com.google.android.gms.permission.AD_ID',
      'android.permission.ACCESS_ADSERVICES_AD_ID',
      'android.permission.ACCESS_ADSERVICES_ATTRIBUTION',
      'com.google.android.finsky.permission.BIND_GET_INSTALL_REFERRER_SERVICE',
    ]) {
      expect(manifest, contains('android:name="$name" tools:node="remove"'));
    }
    final java = Directory('packages/flutter_secure_storage/android')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.java'))
        .map((f) => f.readAsStringSync())
        .join();
    expect(java, contains('AES256_GCM'));
    expect(java, isNot(contains('PKCS7Padding')));
    expect(java, isNot(contains('PKCS1Padding')));
  });
}
