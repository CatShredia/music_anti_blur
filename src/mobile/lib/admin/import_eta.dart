/// Скользящая средняя скорость по отсчётам (время, отправлено байт) за последние [window].
class SpeedMeter {
  SpeedMeter({this.window = const Duration(seconds: 10)});

  final Duration window;
  final _samples = <({DateTime at, int bytes})>[];

  void add(DateTime at, int totalBytes) {
    _samples.add((at: at, bytes: totalBytes));
    _samples.removeWhere((s) => at.difference(s.at) > window);
  }

  /// Байт в секунду или `null`, пока недостаточно данных.
  double? bytesPerSecond() {
    if (_samples.length < 2) {
      return null;
    }
    final first = _samples.first;
    final last = _samples.last;
    final seconds = last.at.difference(first.at).inMilliseconds / 1000;
    final bytes = last.bytes - first.bytes;
    if (seconds <= 0 || bytes <= 0) {
      return null;
    }
    return bytes / seconds;
  }
}

/// Оставшееся время загрузки; `null`, если скорость неизвестна.
Duration? uploadEta({required int remainingBytes, required double? bytesPerSecond}) {
  if (bytesPerSecond == null || bytesPerSecond <= 0) {
    return null;
  }
  if (remainingBytes <= 0) {
    return Duration.zero;
  }
  return Duration(milliseconds: (remainingBytes / bytesPerSecond * 1000).round());
}

/// Оценка обработки по средней длительности уже завершённых треков; `null`, пока ни один не завершился.
Duration? processingEta({required List<Duration> completed, required int remaining}) {
  if (completed.isEmpty) {
    return null;
  }
  final totalMs = completed.fold<int>(0, (sum, d) => sum + d.inMilliseconds);
  return Duration(milliseconds: (totalMs / completed.length * remaining).round());
}

/// Ограничивает прыжки ETA: новое значение не выходит за ±[maxJump] от предыдущего показанного.
Duration smoothEta(Duration? previous, Duration next, {double maxJump = 0.5}) {
  if (previous == null || previous == Duration.zero) {
    return next;
  }
  final min = previous.inMilliseconds * (1 - maxJump);
  final max = previous.inMilliseconds * (1 + maxJump);
  return Duration(milliseconds: next.inMilliseconds.clamp(min, max).round());
}

/// Показывает не чаще раза в [interval]: между тиками возвращает прежнее значение.
class EtaThrottle {
  EtaThrottle({this.interval = const Duration(seconds: 1)});

  final Duration interval;
  DateTime? _lastAt;
  Duration? _shown;

  Duration? get shown => _shown;

  Duration? update(DateTime now, Duration? value) {
    final last = _lastAt;
    if (last != null && now.difference(last) < interval) {
      return _shown;
    }
    _lastAt = now;
    _shown = value == null ? null : smoothEta(_shown, value);
    return _shown;
  }
}

String formatEta(Duration? d) {
  if (d == null) {
    return 'оценивается…';
  }
  final s = d.inSeconds;
  if (s < 60) {
    return '~$s с';
  }
  if (s < 3600) {
    return '~${s ~/ 60} мин ${s % 60} с';
  }
  return '~${s ~/ 3600} ч ${(s % 3600) ~/ 60} мин';
}
