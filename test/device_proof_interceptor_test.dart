import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liaison_officer/core/services/device_attestation_reporter.dart';

/// Refuses calls without the right proof, as DeviceProofFilter does.
class _Server implements HttpClientAdapter {
  final bodies = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final bytes = <int>[];
    await requestStream?.forEach(bytes.addAll);
    bodies.add(utf8.decode(bytes, allowMalformed: true));
    final ok = options.headers[DeviceProofInterceptor.proofHeader] == 'good';
    return ResponseBody.fromString('{}', ok ? 200 : 403, headers: {
      'content-type': ['application/json'],
      if (!ok) DeviceProofInterceptor.requiredHeader: ['required'],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  (Dio, _Server) client(String? proof) {
    final server = _Server();
    final dio = Dio(BaseOptions(baseUrl: 'https://test.invalid'))
      ..httpClientAdapter = server;
    dio.interceptors.add(
      DeviceProofInterceptor(dio, obtainProof: () async => proof),
    );
    return (dio, server);
  }

  Matcher refused() => throwsA(
    isA<DioException>().having((e) => e.response?.statusCode, 'status', 403),
  );

  test('attests and repeats the call once', () async {
    final (dio, server) = client('good');
    expect((await dio.get<dynamic>('/a')).statusCode, 200);
    expect(server.bodies.length, 2);
  });

  test('an upload is repeated with its file', () async {
    final (dio, server) = client('good');
    final form = FormData.fromMap({
      'file': MultipartFile.fromBytes(utf8.encode('photo'), filename: 'a.jpg'),
    });
    expect((await dio.post<dynamic>('/a', data: form)).statusCode, 200);
    expect(server.bodies, everyElement(contains('photo')));
    expect(server.bodies.length, 2);
  });

  test('a phone that cannot attest stays refused, without a loop', () async {
    final (dio, server) = client(null);
    await expectLater(dio.get<dynamic>('/a'), refused());
    expect(server.bodies.length, 1);
  });

  test('a proof the server refuses is tried once only', () async {
    final (dio, server) = client('bad');
    await expectLater(dio.get<dynamic>('/a'), refused());
    expect(server.bodies.length, 2);
  });
}
