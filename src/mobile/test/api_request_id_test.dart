import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_anti_blur/api/api_client.dart';

/// Отвечает одним фиксированным ответом; опционально ставит заголовок X-Request-Id.
class _OneShotAdapter implements HttpClientAdapter {
  _OneShotAdapter(this.status, this.body, {this.headerRequestId});

  final int status;
  final Object body;
  final String? headerRequestId;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/problem+json'],
        if (headerRequestId != null) 'x-request-id': [headerRequestId!],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Future<ApiException> _errorFor(_OneShotAdapter adapter) async {
  FlutterSecureStorage.setMockInitialValues({'access': 'a', 'refresh': 'r', 'device': 'd'});
  final client = ApiClient(baseUrl: 'http://fake', adapter: adapter);
  try {
    await client.me();
  } on ApiException catch (e) {
    return e;
  }
  fail('ожидался ApiException');
}

void main() {
  const bodyRid = '11111111-1111-1111-1111-111111111111';
  const headerRid = '22222222-2222-2222-2222-222222222222';

  group('ApiException.requestId', () {
    test('берётся из поля requestId тела problem-details', () async {
      final e = await _errorFor(_OneShotAdapter(404, {
        'code': 'not_found',
        'title': 'Not found',
        'requestId': bodyRid,
      }, headerRequestId: headerRid));
      expect(e.requestId, bodyRid);
    });

    test('без поля в теле берётся из заголовка X-Request-Id', () async {
      final e = await _errorFor(_OneShotAdapter(500, {
        'code': 'boom',
        'title': 'Boom',
      }, headerRequestId: headerRid));
      expect(e.requestId, headerRid);
    });

    test('пустой requestId в теле не перебивает заголовок', () async {
      final e = await _errorFor(_OneShotAdapter(500, {
        'code': 'boom',
        'title': 'Boom',
        'requestId': '',
      }, headerRequestId: headerRid));
      expect(e.requestId, headerRid);
    });

    test('нет ни поля, ни заголовка -> null', () async {
      final e = await _errorFor(_OneShotAdapter(500, {'code': 'boom', 'title': 'Boom'}));
      expect(e.requestId, isNull);
    });

    test('конструктор принимает requestId необязательно', () {
      expect(ApiException(400, 'bad', 'Bad').requestId, isNull);
      expect(ApiException(400, 'bad', 'Bad', requestId: 'x').requestId, 'x');
    });
  });
}
