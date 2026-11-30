import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_anti_blur/settings/theme_controller.dart';
import 'package:music_anti_blur/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

double _lum(Color c) {
  double ch(double v) => v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
}

double contrast(Color a, Color b) {
  final l1 = _lum(a);
  final l2 = _lum(b);
  return (math.max(l1, l2) + 0.05) / (math.min(l1, l2) + 0.05);
}

void main() {
  for (final entry in {'dark': VizeTheme.dark(), 'light': VizeTheme.light()}.entries) {
    group(entry.key, () {
      final t = entry.value;
      test('has tokens, Inter and all text roles', () {
        expect(t.extension<VizeTokens>(), isNotNull);
        expect(t.textTheme.bodyMedium!.fontFamily, 'Inter');
        for (final s in [
          t.textTheme.displaySmall,
          t.textTheme.headlineSmall,
          t.textTheme.titleLarge,
          t.textTheme.titleMedium,
          t.textTheme.bodyMedium,
          t.textTheme.bodySmall,
          t.textTheme.labelLarge,
          t.textTheme.labelMedium,
          t.textTheme.labelSmall,
        ]) {
          expect(s, isNotNull);
        }
      });
      test('contrast >= 4.5', () {
        final tokens = t.extension<VizeTokens>()!;
        final bg = t.scaffoldBackgroundColor;
        expect(contrast(t.colorScheme.onSurface, bg), greaterThanOrEqualTo(4.5));
        expect(contrast(tokens.textSecondary, bg), greaterThanOrEqualTo(4.5));
        expect(contrast(tokens.textSecondary, tokens.surface), greaterThanOrEqualTo(4.5));
        expect(contrast(t.colorScheme.onPrimary, t.colorScheme.primary), greaterThanOrEqualTo(4.5));
        expect(contrast(t.colorScheme.primary, bg), greaterThanOrEqualTo(4.5));
      });
    });
  }

  test('overlay depends on brightness', () {
    expect(VizeTheme.overlayFor(Brightness.dark).statusBarIconBrightness, Brightness.light);
    expect(VizeTheme.overlayFor(Brightness.light).statusBarIconBrightness, Brightness.dark);
  });

  group('ThemeController', () {
    test('defaults to system and ignores junk', () async {
      SharedPreferences.setMockInitialValues({'theme_mode': 'bogus'});
      expect((await ThemeController.load()).value, ThemeMode.system);
    });

    test('persists mode', () async {
      SharedPreferences.setMockInitialValues({});
      final c = await ThemeController.load();
      await c.setMode(ThemeMode.light);
      expect((await ThemeController.load()).value, ThemeMode.light);
    });
  });

  testWidgets('switching mode changes brightness', (t) async {
    SharedPreferences.setMockInitialValues({});
    final c = ThemeController(ThemeMode.dark);
    Brightness? seen;
    await t.pumpWidget(ValueListenableBuilder<ThemeMode>(
      valueListenable: c,
      builder: (_, mode, _) => MaterialApp(
        theme: VizeTheme.light(),
        darkTheme: VizeTheme.dark(),
        themeMode: mode,
        home: Scaffold(
          body: Column(children: [
            Builder(builder: (ctx) {
              seen = Theme.of(ctx).brightness;
              return const SizedBox();
            }),
            ThemeModeSelector(controller: c),
          ]),
        ),
      ),
    ));
    expect(seen, Brightness.dark);
    await t.tap(find.text('Светлая'));
    await t.pumpAndSettle();
    expect(seen, Brightness.light);
    expect(c.value, ThemeMode.light);
  });
}
