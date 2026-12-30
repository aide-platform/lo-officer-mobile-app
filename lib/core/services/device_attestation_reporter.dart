import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:liaison_officer/core/config/api_config.dart';
import 'package:liaison_officer/core/network/dio_provider.dart';
import 'package:liaison_officer/core/security/device_integrity.dart';
import 'package:liaison_officer/core/session/session_store.dart';

/// Sends a hardware key attestation to the server after login (CIRA / VAPT
/// root-detection finding). The auditors bypassed the on-device root checks
/// with Frida; the server verifies this attestation, which the device's secure
/// hardware signs and Frida cannot forge.
///
/// Monitor mode: the server records the verdict but never refuses service, so
/// this reporter logs the outcome and swallows every error. It never blocks the
/// app or the login. Android only for now; iOS App Attest is a separate step.
class DeviceAttestationReporter {
  DeviceAttestationReporter._();

  /// Fire-and-forget: attest the current device if someone is signed in.
  /// Safe to call more than once; each call uses a fresh challenge.
  static Future<void> reportIfSignedIn() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    final session = SessionStore.current;
    if (session == null || !session.isValid) return;

    try {
      final dio = createDio();

      final challengeResponse =
          await dio.get(ApiConfig.deviceAttestationChallengePath);
      final challengeB64 = _challengeOf(challengeResponse.data);
      if (challengeB64 == null || challengeB64.isEmpty) return;

      final chain = await DeviceIntegrity.attest(base64Decode(challengeB64));
      if (chain == null || chain.isEmpty) {
        // The device could not produce a hardware attestation. In monitor mode
        // that is just logged; nothing is sent.
        debugPrint('Device attestation: no hardware attestation on this device.');
        return;
      }

      final verifyResponse = await dio.post(
        ApiConfig.deviceAttestationPath,
        data: {'challenge': challengeB64, 'certificateChain': chain},
      );
      final verdict = _verdictOf(verifyResponse.data);
      debugPrint('Device attestation: verdict=$verdict');
    } on DioException catch (e) {
      debugPrint(
        'Device attestation skipped '
        '(${e.response?.statusCode ?? e.type}): ${e.message}',
      );
    } catch (e) {
      debugPrint('Device attestation skipped: $e');
    }
  }

  static String? _challengeOf(Object? body) {
    final data = _dataMap(body);
    final challenge = data?['challenge'];
    return challenge is String ? challenge : null;
  }

  static String? _verdictOf(Object? body) {
    final data = _dataMap(body);
    final verdict = data?['verdict'];
    return verdict is String ? verdict : null;
  }

  static Map<String, dynamic>? _dataMap(Object? body) {
    if (body is Map && body['data'] is Map) {
      return (body['data'] as Map).cast<String, dynamic>();
    }
    return null;
  }
}
