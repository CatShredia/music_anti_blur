import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';

import '../api/api_client.dart';
import '../catalog/catalog_models.dart';
import 'admin_api.dart';
import 'folder_parser.dart';
import 'import_eta.dart';
import 'source_uploader.dart';

enum ImportState { waiting, creating, uploading, processing, done, failed, cancelled, skipped }

class ImportItem {
  ImportItem({required this.album, required this.track});

  final ParsedAlbum album;
  final ParsedTrack track;
  ImportState state = ImportState.waiting;
  double progress = 0;
  String? error;
  String? trackId;

  /// Свой токен у каждого трека: отмена одного не задевает остальных.
  CancelToken cancelToken = CancelToken();
  final speed = SpeedMeter();
  final etaThrottle = EtaThrottle();
  DateTime? processingStartedAt;

  int get sizeBytes => track.file.size;

  /// Ожидает запуска при «Продолжить»: не стартовавшие, отменённые и неудачные.
  bool get resumable => state == ImportState.waiting || state == ImportState.cancelled || state == ImportState.failed;

  bool get active =>
      state == ImportState.creating || state == ImportState.uploading || state == ImportState.processing;
}

String describeError(Object e) {
  if (e is ApiException) {
    final fields = e.fieldCodes.entries.map((f) => '${f.key}: ${f.value}').join(', ');
    return fields.isEmpty ? '${e.status} ${e.code}' : '${e.status} ${e.code} ($fields)';
  }
  return '$e';
}

/// Вызовы API, нужные раннеру (выделены ради тестов с фейком).
abstract class ImportApi {
  Future<List<({String id, String name})>> artists();
  Future<String> createArtist(String name);
  Future<String> createAlbum({required String artistId, required String title});
  Future<void> uploadCover({required String albumId, required List<int> bytes, required String fileName, required String contentType});
  Future<String> createTrack({required String albumId, required String artistId, required String title, required int trackNumber});
  Future<List<SearchItem>> search(String query);
  Future<List<String>> albumTrackTitles(String albumId);
}

class ApiImportApi implements ImportApi {
  ApiImportApi(this.api);

  final ApiClient api;

  @override
  Future<List<({String id, String name})>> artists() async {
    final out = <({String id, String name})>[];
    String? cursor;
    do {
      final page = await api.listArtists(cursor: cursor, limit: 100);
      out.addAll([for (final a in page.items) (id: a.id, name: a.name)]);
      cursor = page.nextCursor;
    } while (cursor != null);
    return out;
  }

  @override
  Future<String> createArtist(String name) => api.adminCreateArtistId(name);

  @override
  Future<String> createAlbum({required String artistId, required String title}) =>
      api.adminCreateAlbum(artistId: artistId, title: title);

  @override
  Future<void> uploadCover({
    required String albumId,
    required List<int> bytes,
    required String fileName,
    required String contentType,
  }) =>
      api.adminUploadCover(albumId: albumId, bytes: bytes, fileName: fileName, contentType: contentType);

  @override
  Future<String> createTrack({
    required String albumId,
    required String artistId,
    required String title,
    required int trackNumber,
  }) =>
      api.adminCreateTrack(albumId: albumId, artistId: artistId, title: title, trackNumber: trackNumber);

  @override
  Future<List<SearchItem>> search(String query) => api.adminSearch(query);

  @override
  Future<List<String>> albumTrackTitles(String albumId) async =>
      [for (final t in await api.adminAlbumTracks(albumId)) t.title];
}

String _norm(String s) => s.trim().toLowerCase();

/// Массовый импорт: исполнитель → альбом → обложка → треки → исходники.
///
/// Ошибка одного трека не останавливает остальные. [cancel] останавливает все загрузки: запросы
/// обрываются, активные генерации отменяются на сервере, незавершённые треки получают статус
/// `cancelled` (не стартовавшие остаются `waiting`). [run] можно вызвать повторно: он продолжит
/// `waiting`, `cancelled` и `failed`.
class ImportRunner {
  ImportRunner(this.api, {TrackUploader? uploader, this.trackConcurrency = 2, DateTime Function()? clock})
      : uploader = uploader ?? SourceUploader.forClient(_asClient(api)),
        _clock = clock ?? DateTime.now;

  static ApiClient _asClient(ImportApi api) {
    if (api is ApiImportApi) {
      return api.api;
    }
    throw ArgumentError('uploader is required for a non-ApiImportApi');
  }

  final ImportApi api;
  final TrackUploader uploader;
  final int trackConcurrency;
  final DateTime Function() _clock;

  CancelToken? _runToken;
  List<ImportItem> _items = const [];
  final _active = <ImportItem>{};
  final _processingDurations = <Duration>[];
  final _overallThrottle = EtaThrottle();

  final _artistIds = <String, String>{};
  final _albumIds = <ParsedAlbum, String>{};

  bool get isRunning => _runToken != null && !_runToken!.isCancelled;

  List<ImportItem> plan(List<ParsedAlbum> albums) => _items = [
        for (final album in albums)
          for (final track in album.tracks) ImportItem(album: album, track: track),
      ];

  /// Общая отмена: обрывает запросы активных треков и не даёт стартовать новым.
  void cancel() {
    _runToken?.cancel();
    for (final item in _active.toList()) {
      item.cancelToken.cancel();
    }
  }

  /// Отмена одного трека: активный обрывается, ещё не стартовавший будет пропущен.
  void cancelItem(ImportItem item) => item.cancelToken.cancel();

  /// Отмена всех треков альбома.
  void cancelAlbum(ParsedAlbum album) {
    for (final item in _items.where((i) => i.album == album)) {
      cancelItem(item);
    }
  }

  /// Ищет альбомы, уже существующие у исполнителя, и помечает их ([ParsedAlbum.existing]).
  Future<void> detectDuplicates(List<ParsedAlbum> albums) async {
    for (final album in albums) {
      album.existing = null;
      if (!album.hasArtist || album.title.trim().isEmpty) {
        continue;
      }
      try {
        final found = await api.search(album.title.trim());
        for (final r in found) {
          if (r.type == 'album' &&
              !r.deleted &&
              _norm(r.title) == _norm(album.title) &&
              r.subtitle != null && _norm(r.subtitle!) == _norm(album.artist!)) {
            album.existing = ExistingAlbum(id: r.id, title: r.title);
            break;
          }
        }
      } catch (_) {
        // Поиск недоступен (например, слишком короткий запрос): считаем, что дубля нет.
      }
    }
  }

  Future<void> run(List<ImportItem> items, void Function() onUpdate) async {
    if (isRunning) {
      return;
    }
    // Токен создаётся синхронно, до первого await: нажатие «Остановить» уже не потеряется.
    final token = _runToken = CancelToken();
    _items = items;
    try {
      final pending = items.where((i) => i.state != ImportState.done && i.state != ImportState.skipped).toList();
      for (final item in pending) {
        if (item.cancelToken.isCancelled) {
          item.cancelToken = CancelToken();
        }
      }
      await _loadArtists();

      // Альбомы создаём последовательно, чтобы не плодить дубли, треки грузим параллельно.
      final albumsDone = <ParsedAlbum>{};
      for (final item in pending) {
        if (token.isCancelled) {
          break;
        }
        if (item.cancelToken.isCancelled || !albumsDone.add(item.album)) {
          continue;
        }
        try {
          await _prepareAlbum(item.album, pending.where((i) => i.album == item.album).toList());
        } catch (e) {
          for (final i in pending.where((i) => i.album == item.album)) {
            i.state = ImportState.failed;
            i.error = describeError(e);
          }
        }
        onUpdate();
      }

      var cursor = 0;
      Future<void> worker() async {
        while (!token.isCancelled) {
          if (cursor >= pending.length) {
            return;
          }
          final item = pending[cursor++];
          if (item.state == ImportState.skipped) {
            continue;
          }
          if (item.cancelToken.isCancelled) {
            item.state = ImportState.cancelled;
            item.error = null;
            onUpdate();
            continue;
          }
          if (!_albumIds.containsKey(item.album)) {
            continue;
          }
          await _runItem(item, onUpdate);
        }
      }

      await Future.wait([for (var i = 0; i < min(trackConcurrency, max(1, pending.length)); i++) worker()]);
    } finally {
      _runToken = null;
    }
    onUpdate();
  }

  Future<void> _loadArtists() async {
    if (_artistIds.isNotEmpty) {
      return;
    }
    for (final a in await api.artists()) {
      _artistIds.putIfAbsent(_norm(a.name), () => a.id);
    }
  }

  Future<String> _ensureArtist(String name) async {
    final key = _norm(name);
    final known = _artistIds[key];
    if (known != null) {
      return known;
    }
    final id = await api.createArtist(name.trim());
    _artistIds[key] = id;
    return id;
  }

  /// Создаёт альбом (или подключает существующий) и помечает пропускаемые треки.
  Future<void> _prepareAlbum(ParsedAlbum album, List<ImportItem> albumItems) async {
    if (_albumIds.containsKey(album)) {
      return;
    }
    if (!album.hasArtist) {
      throw StateError('не указан исполнитель');
    }
    final existing = album.existing;
    if (existing != null && album.duplicateMode == DuplicateMode.skip) {
      for (final i in albumItems) {
        i.state = ImportState.skipped;
      }
      return;
    }
    await _ensureArtist(album.artist!);
    if (existing != null) {
      _albumIds[album] = existing.id;
      final have = {for (final t in await api.albumTrackTitles(existing.id)) _norm(t)};
      for (final i in albumItems) {
        if (have.contains(_norm(i.track.title))) {
          i.state = ImportState.skipped;
        }
      }
      return;
    }
    final albumId = await api.createAlbum(artistId: _artistIds[_norm(album.artist!)]!, title: album.title.trim());
    _albumIds[album] = albumId;
    final cover = album.cover;
    if (cover != null) {
      try {
        await api.uploadCover(
          albumId: albumId,
          bytes: await cover.read(),
          fileName: cover.name,
          contentType: extensionOf(cover.name) == 'png' ? 'image/png' : 'image/jpeg',
        );
      } catch (_) {
        // Обложку можно загрузить позже; треки это не блокирует.
      }
    }
  }

  Future<void> _runItem(ImportItem item, void Function() onUpdate) async {
    final token = item.cancelToken;
    item.error = null;
    item.progress = 0;
    _active.add(item);
    try {
      final albumId = _albumIds[item.album]!;
      final artistId = _artistIds[_norm(item.album.artist!)]!;
      if (item.trackId == null) {
        item.state = ImportState.creating;
        onUpdate();
        item.trackId = await api.createTrack(
          albumId: albumId,
          artistId: artistId,
          title: item.track.title,
          trackNumber: item.track.number,
        );
      }
      if (token.isCancelled) {
        throw UploadCancelled();
      }
      item.state = ImportState.uploading;
      onUpdate();
      final bytes = await item.track.file.read();
      final status = await uploader.upload(
        trackId: item.trackId!,
        fileName: item.track.file.name,
        bytes: bytes,
        cancelToken: token,
        onProgress: (stage, progress) {
          final now = _clock();
          if (stage == 'обработка') {
            if (item.state != ImportState.processing) {
              item.processingStartedAt = now;
            }
            item.state = ImportState.processing;
          } else {
            item.state = ImportState.uploading;
          }
          item.progress = progress;
          if (stage == 'загрузка') {
            item.speed.add(now, (progress * item.sizeBytes).round());
          }
          onUpdate();
        },
      );
      if (status.isReady) {
        final started = item.processingStartedAt;
        if (started != null) {
          _processingDurations.add(_clock().difference(started));
        }
        item.state = ImportState.done;
        item.progress = 1;
      } else {
        item.state = ImportState.failed;
        item.error = status.errorMessage ?? status.status;
      }
    } on UploadCancelled {
      item.state = ImportState.cancelled;
      item.progress = 0;
    } catch (e) {
      if (token.isCancelled) {
        item.state = ImportState.cancelled;
        item.progress = 0;
      } else {
        item.state = ImportState.failed;
        item.error = describeError(e);
      }
    } finally {
      _active.remove(item);
    }
    onUpdate();
  }

  // ---------------------------------------------------------------- ETA

  /// ETA трека (не чаще раза в секунду). `null` — «оценивается…» или трек не в работе.
  Duration? itemEta(ImportItem item) {
    final now = _clock();
    Duration? raw;
    if (item.state == ImportState.uploading) {
      raw = uploadEta(
        remainingBytes: ((1 - item.progress) * item.sizeBytes).round(),
        bytesPerSecond: item.speed.bytesPerSecond(),
      );
    } else if (item.state == ImportState.processing) {
      final avg = processingEta(completed: _processingDurations, remaining: 1);
      final started = item.processingStartedAt;
      if (avg != null && started != null) {
        final left = avg - now.difference(started);
        raw = left.isNegative ? Duration.zero : left;
      }
    } else {
      return null;
    }
    return item.etaThrottle.update(now, raw);
  }

  /// Общий ETA: остаток загрузки по суммарной скорости плюс обработка оставшихся треков.
  Duration? overallEta() {
    final left = _items.where((i) => i.state != ImportState.done && i.state != ImportState.skipped).toList();
    if (left.isEmpty) {
      return Duration.zero;
    }
    var remainingBytes = 0;
    var speed = 0.0;
    for (final i in left) {
      if (i.state == ImportState.processing) {
        continue;
      }
      remainingBytes += ((i.state == ImportState.uploading ? 1 - i.progress : 1) * i.sizeBytes).round();
      speed += i.state == ImportState.uploading ? (i.speed.bytesPerSecond() ?? 0) : 0;
    }
    Duration? upload = Duration.zero;
    if (remainingBytes > 0) {
      upload = uploadEta(remainingBytes: remainingBytes, bytesPerSecond: speed > 0 ? speed : null);
    }
    final proc = processingEta(completed: _processingDurations, remaining: left.length);
    final raw = (upload == null || proc == null) ? null : upload + Duration(milliseconds: proc.inMilliseconds ~/ trackConcurrency);
    return _overallThrottle.update(_clock(), raw);
  }
}
