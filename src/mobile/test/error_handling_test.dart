import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_anti_blur/api/api_client.dart';
import 'package:music_anti_blur/errors/error_reporter.dart';
import 'package:music_anti_blur/errors/error_text.dart';

/// Адаптер, который отвечает исключением Dio или ответом [make].
class _Adapter implements HttpClientAdapter {
  _Adapter(this.make);
  final Object Function(RequestOptions o) make;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final r = make(options);
    if (r is ResponseBody) return r;
    throw r;
  }

  @override
  void close({bool force = false}) {}
}

ApiClient _apiFailingWith(Object Function(RequestOptions o) make) {
  FlutterSecureStorage.setMockInitialValues({});
  return ApiClient(baseUrl: 'http://fake', adapter: _Adapter(make));
}

void main() {
  group('errorText', () {
    test('known API code keeps its message', () {
      expect(
        errorText(ApiException(401, 'invalid_credentials', 'x')),
        'Неверный логин или пароль',
      );
    });

    test('unknown API code falls back to HTTP status', () {
      expect(errorText(ApiException(403, 'weird', 'x')), 'Недостаточно прав');
      expect(
        errorText(ApiException(404, 'error', 'x')),
        contains('Не найдено'),
      );
      expect(
        errorText(ApiException(413, 'error', 'x')),
        contains('слишком большой'),
      );
      expect(
        errorText(ApiException(429, 'error', 'x')),
        contains('Слишком много запросов'),
      );
      expect(
        errorText(ApiException(500, 'error', 'x')),
        contains('Ошибка на сервере'),
      );
      expect(
        errorText(ApiException(503, 'error', 'x')),
        contains('временно недоступен'),
      );
    });

    test(
      'common non-API exceptions get friendly text, never a stack or type name',
      () {
        expect(errorText(TimeoutException('t')), contains('не отвечает'));
        expect(
          errorText(const FormatException('bad json')),
          contains('неожиданный ответ'),
        );
        expect(errorText(StateError('boom')), contains('Что-то пошло не так'));
        expect(
          errorText(Exception('SocketException: Failed host lookup')),
          'Нет связи с сервером',
        );
        expect(
          errorText(Exception('internal detail')),
          isNot(contains('internal detail')),
        );
      },
    );

    test('detailed text adds field errors', () {
      final e = ApiException(
        400,
        'validation_failed',
        'x',
        errors: {
          'title': ['title_length'],
        },
      );
      expect(
        errorTextDetailed(e),
        'Проверьте поля формы (title: Название: 1–200 символов)',
      );
    });
  });

  group('Dio errors map to API codes', () {
    Future<ApiException> errorFor(DioExceptionType type) async {
      final api = _apiFailingWith(
        (o) => DioException(requestOptions: o, type: type),
      );
      try {
        await api.search('ab');
      } on ApiException catch (e) {
        return e;
      }
      throw StateError('no exception');
    }

    test('timeouts', () async {
      expect((await errorFor(DioExceptionType.receiveTimeout)).code, 'timeout');
      expect((await errorFor(DioExceptionType.sendTimeout)).code, 'timeout');
      expect(
        (await errorFor(DioExceptionType.connectionTimeout)).code,
        'connection_failed',
      );
    });

    test('connection problems', () async {
      expect(
        (await errorFor(DioExceptionType.connectionError)).code,
        'connection_failed',
      );
      expect(
        (await errorFor(DioExceptionType.badCertificate)).code,
        'connection_failed',
      );
      expect((await errorFor(DioExceptionType.unknown)).code, 'connection_failed');
    });

    test('cancel', () async {
      expect((await errorFor(DioExceptionType.cancel)).code, 'cancelled');
    });

    test('non-JSON error body uses the status text', () async {
      final api = _apiFailingWith(
        (o) => ResponseBody.fromString(
          '<html>Bad gateway</html>',
          502,
          headers: {
            Headers.contentTypeHeader: ['text/html'],
          },
        ),
      );
      try {
        await api.search('ab');
        fail('no exception');
      } on ApiException catch (e) {
        expect(e.status, 502);
        expect(e.localizedMessage, contains('временно недоступен'));
      }
    });
  });

  group('ErrorReporter', () {
    late List<Map<String, Object?>> sent;
    late DateTime now;
    late ErrorReporter reporter;

    setUp(() {
      sent = [];
      now = DateTime(2026, 1, 1);
      reporter = ErrorReporter(
        app: 'app',
        sink: (r) async => sent.add(r),
        clock: () => now,
      );
    });

    test('reports bugs, skips expected API errors', () async {
      reporter.handle(
        StateError('bug'),
        StackTrace.current,
        source: 'platform',
        notify: false,
      );
      reporter.handle(
        ApiException(0, 'connection_failed', 'x'),
        null,
        source: 'platform',
        notify: false,
      );
      reporter.handle(
        ApiException(404, 'not_found', 'x'),
        null,
        source: 'platform',
        notify: false,
      );
      await Future<void>.delayed(Duration.zero);
      expect(sent, hasLength(1));
      expect(sent.single['app'], 'app');
      expect(sent.single['source'], 'platform');
      expect(sent.single['message'], contains('bug'));
      expect(sent.single['stack'], isNotNull);
    });

    test('5xx API errors are reported with the request id', () async {
      reporter.handle(
        ApiException(500, 'error', 'x', requestId: 'rid-9'),
        null,
        source: 'zone',
        notify: false,
      );
      await Future<void>.delayed(Duration.zero);
      expect(sent.single['requestId'], 'rid-9');
    });

    test('same error is reported once per minute', () async {
      for (var i = 0; i < 3; i++) {
        reporter.handle(
          StateError('same'),
          null,
          source: 'platform',
          notify: false,
        );
        await Future<void>.delayed(Duration.zero);
      }
      expect(sent, hasLength(1));
      now = now.add(const Duration(minutes: 2));
      reporter.handle(
        StateError('same'),
        null,
        source: 'platform',
        notify: false,
      );
      await Future<void>.delayed(Duration.zero);
      expect(sent, hasLength(2));
    });

    test('session cap and failing sink do not throw', () async {
      final r = ErrorReporter(
        app: 'admin',
        sink: (_) async => throw Exception('offline'),
      );
      for (var i = 0; i < ErrorReporter.maxReportsPerSession + 5; i++) {
        r.handle(StateError('e$i'), null, source: 'platform', notify: false);
        await Future<void>.delayed(Duration.zero);
      }
    });

    testWidgets('uncaught error shows a friendly toast', (t) async {
      final key = GlobalKey<ScaffoldMessengerState>();
      reporter.messengerKey = key;
      await t.pumpWidget(
        MaterialApp(scaffoldMessengerKey: key, home: const Scaffold()),
      );
      reporter.handle(
        ApiException(403, 'error', 'Forbidden'),
        null,
        source: 'platform',
      );
      await t.pump();
      expect(find.text('Недостаточно прав'), findsOneWidget);
    });

    testWidgets('BrokenWidget replaces the red error screen', (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: BrokenWidget(
            details: FlutterErrorDetails(exception: StateError('layout')),
          ),
        ),
      );
      expect(find.text('Не удалось показать этот блок'), findsOneWidget);
    });
  });
}
