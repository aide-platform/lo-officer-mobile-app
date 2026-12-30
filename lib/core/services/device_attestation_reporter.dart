import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:liaison_officer/core/config/api_config.dart';
import 'package:liaison_officer/core/network/dio_provider.dart';
import 'package:liaison_officer/core/security/device_integrity.dart';
import 'package:liaison_officer/core/session/session_store.dart';

/// Proves to the server that this phone is genuine and not rooted (CIRA / VAPT
/// root detection): the phone's secure hardware signs an attestation and the
/// server answers with a proof for this login. [DeviceProofInterceptor] sends
/// the proof with every call.
///
/// Android only. The iPhone app needs Apple App Attest, a separate step.
class DeviceAttestationReporter {
  DeviceAttestationReporter._();

  static String? _proof;
  static String? _proofToken;
  static Future<String?>? _running;
  static String? _runningToken;

  /// The proof for the current login, or null when there is none (yet).
  static String? get proof {
    final token = SessionStore.current?.accessToken;
    return token != null && token == _proofToken ? _proof : null;
  }

  static Future<void> reportIfSignedIn() async {
    await obtainProof();
  }

  /// Attests this phone. Callers at the same time share one attempt. Returns
  /// null on any failure and never throws.
  static Future<String?> obtainProof() {
    final session = SessionStore.current;
    final token = session?.accessToken;
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        session == null ||
        token == null ||
        !session.isValid) {
      return Future.value();
    }
    final running = _running;
    if (running != null && _runningToken == token) return running;
    _runningToken = token;
    late final Future<String?> attempt;
    attempt = _attest(token).whenComplete(() {
      if (identical(_running, attempt)) _running = null;
    });
    return _running = attempt;
  }

  static Future<String?> _attest(String token) async {
    try {
      final dio = createDio(accessToken: token);
      final challenge =
          _data(await dio.get(ApiConfig.deviceAttestationChallengePath))['challenge'];
      if (challenge is! String) return null;
      final chain = await DeviceIntegrity.attest(base64Decode(challenge));
      if (chain == null || chain.isEmpty) return null;
      final result = _data(await dio.post(
        ApiConfig.deviceAttestationPath,
        data: {'challenge': challenge, 'certificateChain': chain},
      ));
      final proof = result['proof'];
      if (proof is! String) return null;
      _proof = proof;
      _proofToken = token;
      return proof;
    } catch (e) {
      if (kDebugMode) debugPrint('Device attestation failed: $e');
      return null;
    }
  }

  static Map<dynamic, dynamic> _data(Response<dynamic> response) {
    final body = response.data;
    final data = body is Map ? body['data'] : null;
    return data is Map ? data : const {};
  }
}

/// Adds the device proof to each call. When the server asks for one, attests
/// and repeats the call once.
class DeviceProofInterceptor extends Interceptor {
  DeviceProofInterceptor(this._dio, {Future<String?> Function()? obtainProof})
    : _obtainProof = obtainProof ?? DeviceAttestationReporter.obtainProof;

  static const proofHeader = 'X-Device-Proof';
  static const platformHeader = 'X-App-Platform';
  static const requiredHeader = 'x-device-check';
  static const _retried = 'deviceProofRetried';

  final Dio _dio;
  final Future<String?> Function() _obtainProof;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    options.headers[platformHeader] = defaultTargetPlatform == TargetPlatform.iOS
        ? 'ios'
        : 'android';
    final proof = DeviceAttestationReporter.proof;
    if (proof != null) options.headers[proofHeader] = proof;
    handler.next(options);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final options = err.requestOptions;
    if (err.response?.headers.value(requiredHeader) != 'required' ||
        options.extra[_retried] == true) {
      return handler.next(err);
    }
    final proof = await _obtainProof();
    if (proof == null) return handler.next(err);
    options.extra[_retried] = true;
    options.headers[proofHeader] = proof;
    // A form can be sent only once, so the repeat needs a copy.
    final data = options.data;
    if (data is FormData) options.data = data.clone();
    try {
      handler.resolve(await _dio.fetch<dynamic>(options));
    } on DioException catch (e) {
      handler.reject(e);
    }
  }
}
