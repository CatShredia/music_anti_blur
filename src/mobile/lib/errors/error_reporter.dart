import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../api/api_client.dart';
import 'error_text.dart';

/// Отправка отчёта на сервер (`POST /api/v1/client-errors`); подменяется в тестах.
typedef ClientErrorSink = Future<void> Function(Map<String, Object?> report);

/// Глобальный перехват непойманных исключений: лог в консоль, отчёт на сервер,
/// понятный тост вместо «тихой» ошибки и аккуратная заглушка вместо красного экрана.
class ErrorReporter {
  ErrorReporter({
    required this.app,
    required ClientErrorSink sink,
    this.messengerKey,
    DateTime Function()? clock,
  }) : _sink = sink,
       _clock = clock ?? DateTime.now;

  /// `app` или `admin`.
  final String app;
  final ClientErrorSink _sink;
  final DateTime Function() _clock;

  /// Куда показывать тост об ошибке (ScaffoldMessenger приложения).
  GlobalKey<ScaffoldMessengerState>? messengerKey;

  /// Текущий маршрут для отчёта.
  String Function()? route;

  static const maxReportsPerSession = 20;
  static const dedupeWindow = Duration(minutes: 1);

  final _recent = <String, DateTime>{};
  int _sent = 0;
  bool _sending = false;

  /// Ставит обработчики Flutter и платформы. Вызывать до `runApp`.
  void install() {
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      if (kDebugMode) {
        // В отладке оставляем стандартный вывод с подробностями.
        (previous ?? FlutterError.presentError)(details);
      } else {
        debugPrint(
          'FlutterError: ${details.exceptionAsString()}\n${details.stack}',
        );
      }
      handle(
        details.exception,
        details.stack,
        source: details.silent ? 'widget' : 'flutter',
        notify: false,
      );
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      debugPrint('Uncaught: $error\n$stack');
      handle(error, stack, source: 'platform');
      return true;
    };
    ErrorWidget.builder = (details) => BrokenWidget(details: details);
  }

  /// Обработка исключения: тост (если [notify]) и отчёт на сервер.
  /// Ожидаемые ошибки API (4xx, нет сети) не отправляются: это не баги клиента.
  void handle(
    Object error,
    StackTrace? stack, {
    required String source,
    bool notify = true,
  }) {
    if (notify) {
      showError(error);
    }
    if (!shouldReport(error)) {
      return;
    }
    unawaited(_report(error, stack, source));
  }

  /// Показывает понятный текст ошибки в тосте.
  void showError(Object error) {
    final messenger = messengerKey?.currentState;
    if (messenger == null) {
      return;
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(errorText(error))));
  }

  /// Нужно ли слать отчёт: ошибки API отправляем только 5xx (без сети и 4xx — штатные ситуации).
  static bool shouldReport(Object error) {
    if (error is ApiException) {
      return error.status >= 500;
    }
    return true;
  }

  Future<void> _report(Object error, StackTrace? stack, String source) async {
    if (_sending || _sent >= maxReportsPerSession) {
      return;
    }
    final message = '${error.runtimeType}: $error';
    final now = _clock();
    _recent.removeWhere((_, at) => now.difference(at) > dedupeWindow);
    if (_recent.containsKey(message)) {
      return;
    }
    _recent[message] = now;
    _sent++;
    _sending = true;
    try {
      await _sink({
        'app': app,
        'source': source,
        'message': message,
        'stack': stack?.toString(),
        'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
        'route': route?.call(),
        'requestId': error is ApiException ? error.requestId : null,
      });
    } catch (e) {
      // Отчёт не должен порождать новых отчётов.
      debugPrint('client error report failed: $e');
    } finally {
      _sending = false;
    }
  }
}

/// Заглушка вместо красного экрана ошибки сборки виджета.
class BrokenWidget extends StatelessWidget {
  const BrokenWidget({super.key, required this.details});

  final FlutterErrorDetails details;

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, color: Color(0xFFE5534B)),
              const SizedBox(height: 6),
              const Text(
                'Не удалось показать этот блок',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFF9E9E9E), fontSize: 13),
              ),
              if (kDebugMode)
                Text(
                  details.exceptionAsString(),
                  textAlign: TextAlign.center,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF9E9E9E),
                    fontSize: 11,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
