import 'package:flutter_test/flutter_test.dart';
import 'package:music_anti_blur/admin/import_eta.dart';

void main() {
  final t0 = DateTime(2026, 1, 1, 12);

  test('speed meter uses only the last 10 seconds', () {
    final m = SpeedMeter();
    m.add(t0, 0);
    expect(m.bytesPerSecond(), isNull);
    m.add(t0.add(const Duration(seconds: 5)), 5000);
    expect(m.bytesPerSecond(), 1000);
    m.add(t0.add(const Duration(seconds: 20)), 50000);
    // старые отсчёты вышли из окна: остался только последний, скорость неизвестна
    expect(m.bytesPerSecond(), isNull);
    m.add(t0.add(const Duration(seconds: 25)), 65000);
    expect(m.bytesPerSecond(), 3000);
  });

  test('upload eta', () {
    expect(uploadEta(remainingBytes: 6000, bytesPerSecond: 1000), const Duration(seconds: 6));
    expect(uploadEta(remainingBytes: 6000, bytesPerSecond: null), isNull);
    expect(uploadEta(remainingBytes: 0, bytesPerSecond: 10), Duration.zero);
  });

  test('processing eta: unknown until first completion, then average', () {
    expect(processingEta(completed: [], remaining: 3), isNull);
    expect(
      processingEta(completed: [const Duration(seconds: 10), const Duration(seconds: 20)], remaining: 2),
      const Duration(seconds: 30),
    );
  });

  test('smoothing limits jumps to 50 percent', () {
    expect(smoothEta(const Duration(seconds: 100), const Duration(seconds: 400)), const Duration(seconds: 150));
    expect(smoothEta(const Duration(seconds: 100), const Duration(seconds: 10)), const Duration(seconds: 50));
    expect(smoothEta(null, const Duration(seconds: 7)), const Duration(seconds: 7));
  });

  test('throttle updates at most once per second', () {
    final th = EtaThrottle();
    expect(th.update(t0, const Duration(seconds: 100)), const Duration(seconds: 100));
    expect(
      th.update(t0.add(const Duration(milliseconds: 400)), const Duration(seconds: 90)),
      const Duration(seconds: 100),
    );
    expect(th.update(t0.add(const Duration(seconds: 1)), const Duration(seconds: 90)), const Duration(seconds: 90));
  });

  test('format', () {
    expect(formatEta(null), 'оценивается…');
    expect(formatEta(const Duration(seconds: 42)), '~42 с');
    expect(formatEta(const Duration(seconds: 125)), '~2 мин 5 с');
  });
}
