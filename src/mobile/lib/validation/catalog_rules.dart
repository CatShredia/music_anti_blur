import 'auth_rules.dart';

/// Правила поиска и полей каталога совпадают с API (`CatalogValidation`).
class CatalogRules {
  static const queryMin = 2;
  static const queryMax = 100;

  static const required = AuthRules.required;
  static const searchQuery = 'search_query';
  static const yearRange = 'year_range';
  static const trackNumber = 'track_number';
  static const duration = 'duration';
  static const nameLength = 'name_length';
  static const titleLength = 'title_length';
  static const coverKey = 'cover_object_key';
  static const coverType = 'cover_type';
  static const fileTooLarge = 'file_too_large';
  static const isrcFormat = 'isrc_format';
  static const limitRange = 'limit_range';

  static final _isrc = RegExp(r'^[A-Z]{2}[A-Z0-9]{3}\d{7}$');

  static const isrcHint =
      'ISRC (International Standard Recording Code) — 12-символьный международный код записи, '
      'например RUA1D2400001: страна (2), регистрант (3), год (2), номер (5). '
      'Нужен для отчётности и поиска дублей; можно оставить пустым';

  /// Убирает дефисы и пробелы по краям; пустое значение допустимо.
  static String normalizeIsrc(String value) => value.trim().replaceAll('-', '');

  /// Код ошибки формата ISRC или `null` (пустое поле допустимо).
  static String? isrcCode(String? value) {
    final normalized = normalizeIsrc(value ?? '');
    if (normalized.isEmpty) {
      return null;
    }
    return _isrc.hasMatch(normalized) ? null : isrcFormat;
  }

  static String? queryCode(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return required;
    }
    if (trimmed.length < queryMin || trimmed.length > queryMax) {
      return searchQuery;
    }
    return null;
  }

  static Map<String, String> search(String q) {
    final code = queryCode(q);
    return code == null ? const {} : {'q': code};
  }
}
