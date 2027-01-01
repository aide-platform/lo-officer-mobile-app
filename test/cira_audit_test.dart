import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liaison_officer/core/config/api_config.dart';
import 'package:liaison_officer/core/services/pick_services.dart';
import 'package:liaison_officer/core/session/auth_session.dart';
import 'package:liaison_officer/core/session/session_store.dart';
import 'package:liaison_officer/features/liaison_officer/data/cache/lo_portal_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// CIRA audit, 23 Dec 2026.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  /// Everything readable in FlutterSharedPreferences.xml on a rooted phone.
  Future<String> plainPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getKeys().map((k) => '$k=${prefs.get(k)}').join('\n');
  }

  group('2.5 local storage', () {
    test('email, role and alerts are not in plain prefs', () async {
      await SessionStore.save(
        AuthSession(
          email: 'lo@example.test',
          role: 'LIAISON_OFFICER',
          accessToken: 'token',
          expiresAt: DateTime.now().add(const Duration(hours: 1)),
        ),
      );
      await LoPortalCache.pushAlert(title: 'Upcoming task', body: 'For Asha');

      final plain = await plainPrefs();
      expect(plain, isNot(contains('lo@example.test')));
      expect(plain, isNot(contains('LIAISON_OFFICER')));
      expect(plain, isNot(contains('Asha')));

      final session = await SessionStore.load();
      expect(session?.email, 'lo@example.test');
      expect(session?.role, 'LIAISON_OFFICER');
      expect((await LoPortalCache.loadAlerts()).single['body'], 'For Asha');
    });

    test('an update moves the old plain values and keeps the login', () async {
      SharedPreferences.setMockInitialValues({
        'auth_email': 'lo@example.test',
        'auth_role': 'LIAISON_OFFICER',
        'cap_lo_alerts': jsonEncode([
          {'title': 'T', 'body': 'For Asha', 'at': '2026-12-01T10:00:00Z'},
        ]),
        'cap_lo_helplines': '[]',
      });
      FlutterSecureStorage.setMockInitialValues({
        'auth_access_token': 'token',
        'auth_expires_at': DateTime.now()
            .add(const Duration(hours: 1))
            .toIso8601String(),
      });

      expect((await SessionStore.load())?.email, 'lo@example.test');
      expect(await LoPortalCache.loadAlerts(), hasLength(1));
      await LoPortalCache.loadHelplines();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), {'secure_cache_present'});
    });

    test('alerts pushed at the same time are all kept', () async {
      await Future.wait([
        for (var i = 0; i < 5; i++)
          LoPortalCache.pushAlert(title: 'T', body: '$i', dedupeKey: 'k$i'),
      ]);
      expect(await LoPortalCache.loadAlerts(), hasLength(5));
    });

    test('logout removes them', () async {
      await LoPortalCache.pushAlert(title: 'T', body: 'B');
      await LoPortalCache.clearOfficerData();
      expect(await LoPortalCache.loadAlerts(), isEmpty);
    });
  });

  group('2.1 image upload', () {
    test('a script behind a JPEG header is refused', () async {
      final payload = Uint8List.fromList([
        0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, ...ascii.encode('JFIF'), 0x00, //
        ...ascii.encode(r'<?php system($_GET[cmd]); ?>'),
      ]);
      expect(await ImagePickService.isJpegOrPng(payload), isFalse);
    });

    test('a real PNG is accepted', () async {
      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
      );
      expect(await ImagePickService.isJpegOrPng(png), isTrue);
    });
  });

  test('a build without settings talks to GCP', () {
    expect(ApiConfig.apiGatewayUrl, 'https://aeroindia.evenuefy.com/api');
  });
}
