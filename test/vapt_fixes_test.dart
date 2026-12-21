import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liaison_officer/core/network/certificate_pinning_io.dart';
import 'package:liaison_officer/core/network/pinned_roots.dart';
import 'package:liaison_officer/core/security/device_integrity.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:liaison_officer/features/liaison_officer/data/cache/lo_offline_store.dart';
import 'package:liaison_officer/core/services/device_downloads.dart';
import 'package:liaison_officer/core/storage/secure_cache.dart';
import 'package:liaison_officer/features/liaison_officer/data/cache/lo_portal_cache.dart';
import 'package:liaison_officer/features/liaison_officer/data/models/cap/cap_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SecureCache', () {
    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({});
    });

    test('moves a value from older prefs into secure storage', () async {
      SharedPreferences.setMockInitialValues({'cap_lo_profile': '{"a":1}'});

      expect(await SecureCache.read('cap_lo_profile'), '{"a":1}');

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('cap_lo_profile'), isNull);
      expect(
        await SecureCache.storage.read(key: 'cache.cap_lo_profile'),
        '{"a":1}',
      );
      expect(await SecureCache.read('cap_lo_profile'), '{"a":1}');
    });

    test('drops a value left from an earlier install', () async {
      // Keychain survived an uninstall; SharedPreferences (the marker) did not.
      FlutterSecureStorage.setMockInitialValues({
        'cache.cap_lo_profile': '{"old":true}',
      });

      expect(await SecureCache.read('cap_lo_profile'), isNull);
      expect(
        await SecureCache.storage.read(key: 'cache.cap_lo_profile'),
        isNull,
      );
    });

    test('profile with Aadhaar is not kept in plain prefs', () async {
      await LoPortalCache.saveProfile(
        LiaisonOfficerDto.fromJson({
          'id': 'lo-1',
          'firstName': 'Test',
          'aadhaarNumber': '123456789012',
        }),
      );

      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys()) {
        expect('${prefs.get(key)}', isNot(contains('123456789012')));
      }
      final loaded = await LoPortalCache.loadProfile();
      expect(loaded?.aadhaarNumber, '123456789012');

      await LoPortalCache.clearOfficerData();
      expect(await LoPortalCache.loadProfile(), isNull);
    });
  });

  group('LoOfflineStore encryption', () {
    late Directory dir;

    setUp(() async {
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({});
      dir = await Directory.systemTemp.createTemp('lo_hive_');
    });

    tearDown(() async {
      await LoOfflineStore.close();
      await Hive.close();
      await dir.delete(recursive: true);
    });

    test('moves an older plain box into an encrypted one', () async {
      // Box as written by app 1.0.12: plain, with a queued offline write.
      Hive.init(dir.path);
      final plain = await Hive.openBox('lo_offline');
      await plain.put('task_status_queue', '[{"taskId":"T-PLAIN-42"}]');
      await plain.close();

      await LoOfflineStore.initAt(dir.path);

      final queue = await LoOfflineStore.peekQueue();
      expect(queue.single['taskId'], 'T-PLAIN-42');

      await LoOfflineStore.close();
      final bytes = await File('${dir.path}/lo_offline.hive').readAsBytes();
      expect(String.fromCharCodes(bytes), isNot(contains('T-PLAIN-42')));

      // Second start: already encrypted, data still there.
      await LoOfflineStore.initAt(dir.path);
      expect((await LoOfflineStore.peekQueue()).single['taskId'], 'T-PLAIN-42');
    });
  });

  group('DeviceIntegrityGate', () {
    Widget app(DeviceIntegrityResult r, {bool enforce = true}) => MaterialApp(
      home: DeviceIntegrityGate(
        result: r,
        enforce: enforce,
        child: const Text('home'),
      ),
    );

    testWidgets('an emulator alone is not blocked', (tester) async {
      await tester.pumpWidget(app(const DeviceIntegrityResult(emulator: true)));
      expect(find.text('App blocked'), findsNothing);
      expect(find.text('home'), findsOneWidget);
    });

    testWidgets('a rooted phone is blocked with no way past it', (
      tester,
    ) async {
      await tester.pumpWidget(app(const DeviceIntegrityResult(rooted: true)));
      expect(find.text('App blocked'), findsOneWidget);
      expect(find.text('home'), findsNothing);
      expect(find.text('Close app'), findsOneWidget);
      expect(find.text('I understand'), findsNothing);
    });

    testWidgets('a hooked app is blocked', (tester) async {
      await tester.pumpWidget(app(const DeviceIntegrityResult(hooked: true)));
      expect(find.text('App blocked'), findsOneWidget);
      expect(find.text('home'), findsNothing);
    });

    testWidgets(
      'a repackaged app is blocked with the official-source message',
      (tester) async {
        await tester.pumpWidget(
          app(const DeviceIntegrityResult(signatureValid: false)),
        );
        expect(find.text('home'), findsNothing);
        expect(find.textContaining('not the official'), findsOneWidget);
      },
    );

    testWidgets('debug builds are not blocked', (tester) async {
      await tester.pumpWidget(
        app(const DeviceIntegrityResult(rooted: true), enforce: false),
      );
      expect(find.text('home'), findsOneWidget);
    });

    test('fromMap reads the native result', () {
      final r = DeviceIntegrityResult.fromMap({
        'rooted': true,
        'hooked': false,
        'signatureValid': null,
        'reasons': ['su binary'],
      });
      expect(r.rooted, isTrue);
      expect(r.signatureValid, isNull);
      expect(r.reasons, ['su binary']);
      expect(r.atRisk, isTrue);
    });
  });

  group('DeviceIntegrity on iOS', () {
    const channel = MethodChannel('com.bel.liaison_officer/security');
    final calls = <String>[];
    Map<String, Object?> native = {};

    setUp(() {
      calls.clear();
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call.method);
            return call.method == 'check' ? native : null;
          });
    });

    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('runs the native check, not a clean default', () async {
      native = {
        'rooted': true,
        'emulator': false,
        'hooked': false,
        'debuggerAttached': false,
        'debuggable': false,
        'signatureValid': true,
        'reasons': ['jailbreak files'],
      };
      final r = await DeviceIntegrity.check();
      expect(calls, ['check']);
      expect(r.rooted, isTrue);
      expect(r.atRisk, isTrue);
    });

    test('a simulator alone is not a risk', () async {
      native = {
        'rooted': false,
        'emulator': true,
        'hooked': false,
        'debuggerAttached': false,
        'debuggable': false,
        'signatureValid': true,
        'reasons': ['simulator'],
      };
      final r = await DeviceIntegrity.check();
      expect(r.emulator, isTrue);
      expect(r.atRisk, isFalse);
    });

    test('a decrypted or re-signed copy is a risk', () async {
      native = {
        'rooted': false,
        'emulator': false,
        'hooked': false,
        'debuggerAttached': false,
        'debuggable': false,
        'signatureValid': false,
        'reasons': ['app binary decrypted (dumped app)'],
      };
      expect((await DeviceIntegrity.check()).atRisk, isTrue);
    });

    test('a debugger on a release build is a risk', () async {
      native = {
        'rooted': false,
        'emulator': false,
        'hooked': false,
        'debuggerAttached': true,
        'debuggable': false,
        'signatureValid': true,
        'reasons': ['debugger attached'],
      };
      expect((await DeviceIntegrity.check()).atRisk, isTrue);
    });

    testWidgets('the block screen says jailbroken and Close app exits', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: DeviceIntegrityGate(
            result: DeviceIntegrityResult(rooted: true),
            enforce: true,
            child: Text('home'),
          ),
        ),
      );
      expect(find.text('App blocked'), findsOneWidget);
      expect(find.textContaining('jailbroken'), findsOneWidget);
      expect(find.text('home'), findsNothing);
      await tester.tap(find.text('Close app'));
      await tester.pump();
      expect(calls, ['closeApp']);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('Certificate pinning', () {
    test('pinned roots parse and build a TLS context', () {
      expect(pinnedRootCertificates, hasLength(12));
      expect(pinnedSecurityContext, returnsNormally);
    });
  });

  group('DeviceDownloads.safeFileName', () {
    test('keeps a normal name', () {
      expect(
        DeviceDownloads.safeFileName('LO Badge (1).pdf'),
        'LO Badge (1).pdf',
      );
    });

    test('strips folder parts', () {
      expect(DeviceDownloads.safeFileName('../../data/x.pdf'), 'x.pdf');
      expect(DeviceDownloads.safeFileName(r'..\..\x.pdf'), 'x.pdf');
      expect(DeviceDownloads.safeFileName('/etc/passwd'), 'passwd');
    });

    test('replaces unsafe characters and leading dots', () {
      expect(DeviceDownloads.safeFileName('a:b*c?.pdf'), 'a_b_c_.pdf');
      expect(DeviceDownloads.safeFileName('..hidden'), 'hidden');
    });

    test('falls back when nothing is left', () {
      expect(DeviceDownloads.safeFileName('../'), 'download');
      expect(DeviceDownloads.safeFileName('   '), 'download');
    });
  });
}
