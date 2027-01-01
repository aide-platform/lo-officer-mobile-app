import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liaison_officer/core/services/device_attestation_reporter.dart';

/// Refuses calls without the right proof, as DeviceProofFilter does.
class _Server implements HttpClientAdapter {
  _Server({this.behindNginx = false});

  /// nginx swaps the 403 answer for its own page, without our header.
  final bool behindNginx;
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
      if (!ok && !behindNginx) DeviceProofInterceptor.requiredHeader: ['required'],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  (Dio, _Server) client(
    String? proof, {
    String? first,
    bool behindNginx = false,
    bool refused = false,
  }) {
    final server = _Server(behindNginx: behindNginx);
    final dio = Dio(BaseOptions(baseUrl: 'https://test.invalid'))
      ..httpClientAdapter = server;
    dio.interceptors.add(
      DeviceProofInterceptor(
        dio,
        proofForCall: () async => first,
        obtainProof: () async => proof,
        refused: () => refused,
      ),
    );
    return (dio, server);
  }

  Matcher refused() => throwsA(
    isA<DioException>().having((e) => e.response?.statusCode, 'status', 403),
  );

  test('waits for the proof, so the first call already passes', () async {
    final (dio, server) = client(null, first: 'good');
    expect((await dio.get<dynamic>('/a')).statusCode, 200);
    expect(server.bodies.length, 1);
  });

  test('repeats the call when nginx dropped the header', () async {
    final (dio, server) = client('good', behindNginx: true);
    expect((await dio.get<dynamic>('/a')).statusCode, 200);
    expect(server.bodies.length, 2);
  });

  test('a 403 for another reason is not repeated', () async {
    final (dio, server) = client('good', first: 'other', behindNginx: true);
    await expectLater(dio.get<dynamic>('/a'), refused());
    expect(server.bodies.length, 1);
  });

  test('attestation calls never wait for a proof', () async {
    final (dio, server) = client('good', first: 'good');
    await expectLater(
      dio.get<dynamic>('/app/device/attestation/challenge'),
      refused(),
    );
    expect(server.bodies.length, 1);
  });

  test('a refused phone gets the clear message', () async {
    final (dio, _) = client(null, behindNginx: true, refused: true);
    await expectLater(
      dio.get<dynamic>('/a'),
      throwsA(
        isA<DioException>().having(
          (e) => (e.response?.data as Map)['message'],
          'message',
          DeviceProofInterceptor.refusedMessage,
        ),
      ),
    );
  });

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
