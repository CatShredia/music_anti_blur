import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Режим темы приложения: «Система / Светлая / Тёмная», хранится в `shared_preferences`.
class ThemeController extends ValueNotifier<ThemeMode> {
  ThemeController([super.value = ThemeMode.system]);

  static const storageKey = 'theme_mode';

  static ThemeMode parse(String? raw) => ThemeMode.values.firstWhere(
        (m) => m.name == raw,
        orElse: () => ThemeMode.system,
      );

  /// Читает сохранённое значение; при любой ошибке остаётся «Система».
  static Future<ThemeController> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return ThemeController(parse(prefs.getString(storageKey)));
    } catch (e) {
      debugPrint('theme load failed: $e');
      return ThemeController();
    }
  }

  Future<void> setMode(ThemeMode mode) async {
    if (mode == value) {
      return;
    }
    value = mode;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(storageKey, mode.name);
    } catch (e) {
      debugPrint('theme save failed: $e');
    }
  }
}

/// Сегментированный переключатель «Система / Светлая / Тёмная».
class ThemeModeSelector extends StatelessWidget {
  const ThemeModeSelector({super.key, required this.controller});
  final ThemeController controller;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: controller,
      builder: (context, mode, _) => SegmentedButton<ThemeMode>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: ThemeMode.system, label: Text('Система')),
          ButtonSegment(value: ThemeMode.light, label: Text('Светлая')),
          ButtonSegment(value: ThemeMode.dark, label: Text('Тёмная')),
        ],
        selected: {mode},
        onSelectionChanged: (s) => controller.setMode(s.first),
      ),
    );
  }
}
