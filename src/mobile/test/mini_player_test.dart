import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_anti_blur/player/cover_color.dart';
import 'package:music_anti_blur/player/mini_player.dart';
import 'package:music_anti_blur/theme.dart';

Future<List<String>> _pumpMini(WidgetTester t, {bool canNext = true, bool canPrev = true}) async {
  final events = <String>[];
  await t.pumpWidget(MaterialApp(
    theme: VizeTheme.dark(),
    home: Scaffold(
      body: Align(
        alignment: Alignment.bottomCenter,
        child: MiniPlayerView(
          title: 'Song',
          subtitle: 'Band',
          canSkipNext: canNext,
          canSkipPrevious: canPrev,
          onOpen: () => events.add('open'),
          onTogglePlay: () => events.add('toggle'),
          onNext: () => events.add('next'),
          onPrevious: () => events.add('prev'),
        ),
      ),
    ),
  ));
  return events;
}

void main() {
  group('adjustForContrast', () {
    const light = Color(0xFFF4FBF7);

    test('darkens a bright cover colour until contrast with light text >= 4.5', () {
      const source = Color(0xFFFFE082);
      expect(contrastRatio(source, light), lessThan(4.5));
      final result = adjustForContrast(source, light);
      expect(contrastRatio(result, light), greaterThanOrEqualTo(4.5));
    });

    test('keeps a colour that already passes', () {
      const source = Color(0xFF123B2F);
      expect(adjustForContrast(source, light), source);
    });

    test('lightens for dark text', () {
      const dark = Color(0xFF0B1310);
      const source = Color(0xFF1B6B50);
      final result = adjustForContrast(source, dark);
      expect(contrastRatio(result, dark), greaterThanOrEqualTo(4.5));
    });

    test('contrast of black on white is 21', () {
      expect(contrastRatio(const Color(0xFF000000), const Color(0xFFFFFFFF)), closeTo(21, 0.01));
    });
  });

  testWidgets('swipe left calls next, swipe right calls previous', (t) async {
    final events = await _pumpMini(t);
    await t.fling(find.text('Song'), const Offset(-200, 0), 1000);
    await t.pumpAndSettle();
    await t.fling(find.text('Song'), const Offset(200, 0), 1000);
    await t.pumpAndSettle();
    expect(events, ['next', 'prev']);
  });

  testWidgets('swipe is ignored when skipping is unavailable; tap opens the player', (t) async {
    final events = await _pumpMini(t, canNext: false, canPrev: false);
    await t.fling(find.text('Song'), const Offset(-200, 0), 1000);
    await t.pumpAndSettle();
    expect(events, isEmpty);
    await t.tap(find.text('Song'));
    expect(events, ['open']);
  });
}
