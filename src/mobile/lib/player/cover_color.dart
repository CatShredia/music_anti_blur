import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:material_color_utilities/material_color_utilities.dart';

/// Контраст WCAG между двумя цветами (1..21).
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// Подгоняет [source] так, чтобы контраст с [text] был не ниже [minContrast].
/// Если текст светлее фона, фон затемняется, иначе осветляется.
Color adjustForContrast(Color source, Color text, {double minContrast = 4.5}) {
  if (contrastRatio(source, text) >= minContrast) {
    return source;
  }
  final hsl = HSLColor.fromColor(source);
  final darken = text.computeLuminance() > source.computeLuminance();
  var lightness = hsl.lightness;
  var result = source;
  for (var i = 0; i < 100; i++) {
    lightness = darken ? lightness - 0.01 : lightness + 0.01;
    lightness = lightness.clamp(0.0, 1.0);
    result = hsl.withLightness(lightness).toColor();
    if (contrastRatio(result, text) >= minContrast || lightness <= 0 || lightness >= 1) {
      break;
    }
  }
  return result;
}

/// Доминантный цвет обложки: считается один раз на URL, результат кешируется в памяти.
class CoverColor {
  CoverColor._();

  static final Map<String, Future<Color?>> _cache = {};

  static void clear() => _cache.clear();

  static Future<Color?> resolve(String url) => _cache.putIfAbsent(url, () => _extract(url));

  static Future<Color?> _extract(String url) async {
    final completer = Completer<ui.Image?>();
    final stream = ResizeImage(NetworkImage(url), width: 48, height: 48).resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        if (!completer.isCompleted) {
          completer.complete(info.image);
        }
      },
      onError: (_, _) {
        if (!completer.isCompleted) {
          completer.complete(null);
        }
      },
    );
    stream.addListener(listener);
    try {
      final image = await completer.future.timeout(const Duration(seconds: 8), onTimeout: () => null);
      if (image == null) {
        return null;
      }
      final data = await image.toByteData();
      if (data == null) {
        return null;
      }
      final pixels = <int>[];
      for (var i = 0; i + 3 < data.lengthInBytes; i += 4) {
        final r = data.getUint8(i);
        final g = data.getUint8(i + 1);
        final b = data.getUint8(i + 2);
        final a = data.getUint8(i + 3);
        if (a < 128) {
          continue;
        }
        pixels.add((0xFF << 24) | (r << 16) | (g << 8) | b);
      }
      if (pixels.isEmpty) {
        return null;
      }
      final quantized = await QuantizerCelebi().quantize(pixels, 8);
      final ranked = Score.score(quantized.colorToCount, desired: 1);
      return ranked.isEmpty ? null : Color(ranked.first);
    } catch (_) {
      return null;
    } finally {
      stream.removeListener(listener);
    }
  }
}

/// Строит дочерний виджет с цветом обложки (null, пока цвет не готов или обложки нет).
class CoverColorBuilder extends StatefulWidget {
  const CoverColorBuilder({super.key, required this.coverUrl, required this.builder});

  final String? coverUrl;
  final Widget Function(BuildContext context, Color? color) builder;

  @override
  State<CoverColorBuilder> createState() => _CoverColorBuilderState();
}

class _CoverColorBuilderState extends State<CoverColorBuilder> {
  Color? _color;
  String? _loadedFor;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(CoverColorBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.coverUrl != widget.coverUrl) {
      _load();
    }
  }

  void _load() {
    final url = widget.coverUrl;
    if (url == null || url.isEmpty) {
      _color = null;
      _loadedFor = null;
      return;
    }
    _loadedFor = url;
    CoverColor.resolve(url).then((color) {
      if (mounted && _loadedFor == url) {
        setState(() => _color = color);
      }
    });
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _color);
}
