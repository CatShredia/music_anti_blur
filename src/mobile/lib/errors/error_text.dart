import 'dart:async';

import '../api/api_client.dart';
import '../validation/auth_rules.dart';

/// Текст ошибки для пользователя (приложение и админка): по-русски, без стеков и технических деталей.
///
/// [ApiException] — по коду ответа API, а для неизвестного кода — по HTTP-статусу;
/// прочие частые исключения (таймаут, битый ответ сервера, ошибка формата) — общими фразами.
String errorText(Object error) {
  final e = error;
  if (e is ApiException) {
    return e.localizedMessage;
  }
  if (e is TimeoutException) {
    return AuthMessages.problem('timeout');
  }
  // Ответ сервера не совпал с ожидаемой моделью (fromJson): TypeError, FormatException, отсутствующее поле.
  if (e is TypeError || e is FormatException) {
    return 'Сервер вернул неожиданный ответ. Обновите приложение или повторите позже.';
  }
  if (e is StateError || e is ArgumentError || e is RangeError) {
    return 'Что-то пошло не так. Повторите действие.';
  }
  final text = '$e';
  // Ошибки сокетов и XMLHttpRequest, не прошедшие через ApiClient (например, загрузка картинок).
  if (RegExp(
    r'SocketException|XMLHttpRequest|Failed host lookup|Connection (refused|reset|closed)',
    caseSensitive: false,
  ).hasMatch(text)) {
    return AuthMessages.problem('connection_failed');
  }
  return 'Что-то пошло не так. Повторите действие.';
}

/// [errorText] плюс подробности, полезные админу: ошибки полей формы.
String errorTextDetailed(Object error) {
  final base = errorText(error);
  if (error is ApiException && error.hasFieldErrors) {
    final fields = error.localizedFields.entries
        .map((f) => '${f.key}: ${f.value}')
        .join(', ');
    return '$base ($fields)';
  }
  return base;
}
