import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';

/// User-Agent нативного клиента: `MusicAntiBlur/1.0 (Android 14; HONOR X9b)`.
/// Сервер показывает его в «Устройствах», журнале входов и письме о входе.
/// В вебе `null`: браузер подставляет свой User-Agent и менять его не даёт.
Future<String?> clientUserAgent([DeviceInfoPlugin? plugin]) async {
  if (kIsWeb) {
    return null;
  }
  final info = plugin ?? DeviceInfoPlugin();
  try {
    final parts = switch (defaultTargetPlatform) {
      TargetPlatform.android => await info.androidInfo.then((a) => [
            'Android ${a.version.release}',
            _model(a.manufacturer, a.model),
          ]),
      TargetPlatform.iOS => await info.iosInfo.then((i) => ['${i.systemName} ${i.systemVersion}', i.utsname.machine]),
      TargetPlatform.windows => await info.windowsInfo.then((w) => [w.productName, w.computerName]),
      TargetPlatform.macOS => await info.macOsInfo.then((m) => ['macOS ${m.osRelease}', m.model]),
      TargetPlatform.linux => await info.linuxInfo.then((l) => [l.prettyName]),
      _ => <String>[],
    };
    return userAgentFrom(parts);
  } catch (_) {
    return userAgentFrom(const []);
  }
}

/// Собирает строку; пустые части и `;`/`()` (ломают разбор на сервере) убираются.
@visibleForTesting
String userAgentFrom(List<String> parts) {
  final clean = [
    for (final p in parts)
      if (p.replaceAll(RegExp(r'[;()]'), ' ').trim().isNotEmpty) p.replaceAll(RegExp(r'[;()]'), ' ').trim(),
  ];
  return clean.isEmpty ? 'MusicAntiBlur/1.0' : 'MusicAntiBlur/1.0 (${clean.join('; ')})';
}

/// «HONOR» + «HONOR X9b» → «HONOR X9b»; «samsung» + «SM-S911B» → «samsung SM-S911B».
String _model(String manufacturer, String model) =>
    model.toLowerCase().startsWith(manufacturer.toLowerCase()) ? model : '$manufacturer $model';
