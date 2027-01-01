import 'package:dio/dio.dart';
import 'package:liaison_officer/core/auth/domain/auth_repository.dart';
import 'package:liaison_officer/core/config/api_config.dart';
import 'package:liaison_officer/core/network/aide_response.dart';
import 'package:liaison_officer/core/network/api_error_message.dart';
import 'package:liaison_officer/core/network/api_exception.dart';
import 'package:liaison_officer/core/network/dio_provider.dart';
import 'package:liaison_officer/features/liaison_officer/data/models/cap/cap_models.dart';

class DioAuthRepository implements AuthRepository {
  DioAuthRepository({Dio? dio}) : _dio = dio ?? createDio();

  final Dio _dio;

  @override
  Future<void> checkEmail({required String email}) async {
    try {
      await _dio.post(
        ApiConfig.checkEmailPath,
        data: {'email': email.trim()},
      );
    } on DioException catch (e) {
      throw ApiException(
        apiErrorMessage(
          e,
          fallback: 'Unable to verify this email address.',
        ),
        statusCode: e.response?.statusCode,
      );
    }
  }

  @override
  Future<CaptchaResult> fetchCaptcha() async {
    try {
      final res = await _dio.get(ApiConfig.captchaPath);
      final aide = AideResponse.unwrap(
        res.data,
        parseData: (raw) => CaptchaChallenge.fromJson(AideResponse.asMap(raw)),
      );
      final data = aide.data;
      if (data == null || data.captchaId.isEmpty) {
        return const CaptchaResult.failure('Unable to load CAPTCHA.');
      }
      return CaptchaResult.success(
        captchaId: data.captchaId,
        imageBase64: data.imageBase64,
      );
    } on DioException catch (e) {
      return CaptchaResult.failure(
        apiErrorMessage(e, fallback: 'Unable to load CAPTCHA.'),
      );
    }
  }

  @override
  Future<AuthOtpResult> requestOtp({
    required String email,
    required String captchaId,
    required String captchaAnswer,
  }) async {
    try {
      final res = await _dio.post(
        ApiConfig.requestOtpPath,
        data: {
          'email': email.trim(),
          'captchaId': captchaId,
          'captchaAnswer': captchaAnswer.trim(),
        },
      );
      final aide = AideResponse.unwrap(res.data);
      return AuthOtpResult.success(
        email: email.trim().toLowerCase(),
        message: aide.message ?? 'OTP sent successfully.',
        loginTicket: switch (aide.data) {
          {'loginTicket': final String ticket} => ticket,
          _ => null,
        },
      );
    } on DioException catch (e) {
      return AuthOtpResult.failure(
        apiErrorMessage(e, fallback: 'Unable to send OTP.'),
      );
    } catch (e) {
      return AuthOtpResult.failure(
        apiErrorMessage(e, fallback: 'Unable to send OTP.'),
      );
    }
  }

  @override
  Future<AuthOtpResult> resendOtp({
    required String email,
    String? loginTicket,
  }) async {
    try {
      final res = await _dio.post(
        ApiConfig.resendOtpPath,
        data: {
          'email': email.trim(),
          'loginTicket': ?loginTicket,
        },
      );
      final aide = AideResponse.unwrap(res.data);
      return AuthOtpResult.success(
        email: email.trim().toLowerCase(),
        message: aide.message ?? 'OTP resent successfully.',
      );
    } on DioException catch (e) {
      return AuthOtpResult.failure(
        apiErrorMessage(e, fallback: 'Unable to resend OTP.'),
      );
    }
  }

  @override
  Future<AuthOtpResult> verifyOtp({
    required String email,
    required String otp,
    String? loginTicket,
  }) async {
    try {
      final res = await _dio.post(
        ApiConfig.verifyOtpPath,
        data: {
          'email': email.trim(),
          'otp': otp.trim(),
          'loginTicket': ?loginTicket,
        },
      );
      final aide = AideResponse.unwrap(
        res.data,
        parseData: (raw) => JwtSession.fromJson(AideResponse.asMap(raw)),
      );
      final jwt = aide.data;
      if (jwt == null || jwt.accessToken.isEmpty) {
        return const AuthOtpResult.failure('Unable to sign in. Please try again.');
      }
      return AuthOtpResult.success(
        email: jwt.email.isNotEmpty ? jwt.email : email.trim().toLowerCase(),
        message: aide.message ?? 'OTP verified successfully.',
        role: jwt.role,
        accessToken: jwt.accessToken,
        expiresAt: jwt.expiresAt,
        userId: jwt.userId,
      );
    } on DioException catch (e) {
      return AuthOtpResult.failure(
        apiErrorMessage(e, fallback: 'Unable to verify OTP. Please try again.'),
      );
    }
  }

  @override
  Future<AuthCredentialsResult> validateCredentials({
    required String email,
    required String password,
  }) async {
    return const AuthCredentialsResult.failure(
      'Password login is not supported. Use Email OTP.',
    );
  }
}
