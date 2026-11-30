import 'dart:typed_data';

/// Файл, выбранный в браузере. [path] — относительный путь с `/` (для папки: `Артист/Альбом/01 - Трек.mp3`).
class PickedFile {
  PickedFile({required this.path, required this.size, required this.read});

  final String path;
  final int size;
  final Future<Uint8List> Function() read;

  String get name => path.split('/').last;

  String get dir {
    final i = path.lastIndexOf('/');
    return i < 0 ? '' : path.substring(0, i);
  }
}

class ParsedTrack {
  ParsedTrack({required this.file, required this.number, required this.title});

  final PickedFile file;
  int number;
  String title;
}

/// Как поступить с альбомом, который уже есть в каталоге у этого исполнителя.
enum DuplicateMode { skip, addMissing }

class ExistingAlbum {
  const ExistingAlbum({required this.id, required this.title});

  final String id;
  final String title;
}

class ParsedAlbum {
  ParsedAlbum({
    required this.folder,
    required this.title,
    required this.tracks,
    this.artist,
    this.cover,
  });

  final String folder;
  String title;
  String? artist;
  PickedFile? cover;
  final List<ParsedTrack> tracks;

  /// Заполняется проверкой дублей перед стартом.
  ExistingAlbum? existing;
  DuplicateMode duplicateMode = DuplicateMode.skip;

  bool get hasArtist => (artist ?? '').trim().isNotEmpty;
}

final _artistTitle = RegExp(r'^(.+?)\s+[-–—]\s+(.+)$');

/// Шаблон имени `Исполнитель - Название` (после снятия номера). `null`, если шаблон не подошёл.
({String artist, String title})? splitArtistTitle(String name) {
  final m = _artistTitle.firstMatch(name.trim());
  if (m == null) {
    return null;
  }
  return (artist: m.group(1)!.trim(), title: m.group(2)!.trim());
}

const audioExtensions = {'mp3', 'm4a', 'mp4', 'flac', 'wav', 'ogg', 'aac', 'opus'};
const coverBaseNames = {'cover', 'folder', 'front', 'album', 'artwork'};
const coverExtensions = {'jpg', 'jpeg', 'png'};

String extensionOf(String name) {
  final i = name.lastIndexOf('.');
  return i < 0 ? '' : name.substring(i + 1).toLowerCase();
}

String baseNameOf(String name) {
  final i = name.lastIndexOf('.');
  return i <= 0 ? name : name.substring(0, i);
}

final _numberPrefix = RegExp(r'^\s*(\d{1,3})\s*[-._)\s]+\s*(.*)$');

/// Достаёт номер и название трека из имени файла: `01 - Intro.mp3`, `2. Song.flac`, `Song.mp3`.
({int? number, String title}) parseTrackName(String fileName) {
  final base = baseNameOf(fileName).replaceAll('_', ' ').trim();
  final match = _numberPrefix.firstMatch(base);
  if (match == null) {
    return (number: null, title: base);
  }
  final title = match.group(2)!.trim();
  return (number: int.parse(match.group(1)!), title: title.isEmpty ? base : title);
}

/// Группирует выбранные файлы по папкам: одна папка с аудио = один альбом.
/// Номера уникальны внутри альбома, порядок по номеру, затем по имени.
List<ParsedAlbum> parseAlbums(List<PickedFile> files) {
  final byDir = <String, List<PickedFile>>{};
  for (final file in files) {
    byDir.putIfAbsent(file.dir, () => []).add(file);
  }

  final albums = <ParsedAlbum>[];
  final dirs = byDir.keys.toList()..sort();
  for (final dir in dirs) {
    final group = byDir[dir]!;
    final audio = group.where((f) => audioExtensions.contains(extensionOf(f.name))).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (audio.isEmpty) {
      continue;
    }

    PickedFile? cover;
    for (final f in group) {
      if (coverExtensions.contains(extensionOf(f.name)) &&
          coverBaseNames.contains(baseNameOf(f.name).toLowerCase())) {
        cover = f;
        break;
      }
    }

    final parsed = [for (final f in audio) (file: f, name: parseTrackName(f.name))];
    final taken = <int>{};
    var next = 1;
    final tracks = <ParsedTrack>[];
    // Сначала файлы с номером, затем без номера (получают свободные номера по порядку имён).
    for (final p in parsed.where((p) => p.name.number != null && p.name.number! > 0)) {
      var n = p.name.number!;
      while (taken.contains(n)) {
        n++;
      }
      taken.add(n);
      tracks.add(ParsedTrack(file: p.file, number: n, title: p.name.title));
    }
    for (final p in parsed.where((p) => p.name.number == null || p.name.number! <= 0)) {
      while (taken.contains(next)) {
        next++;
      }
      taken.add(next);
      tracks.add(ParsedTrack(file: p.file, number: next, title: p.name.title));
    }
    tracks.sort((a, b) => a.number.compareTo(b.number));

    final parts = dir.isEmpty ? <String>[] : dir.split('/');
    if (parts.length >= 2) {
      // Структура Исполнитель/Альбом/трек.
      albums.add(
        ParsedAlbum(folder: dir, title: parts.last, artist: parts[parts.length - 2], cover: cover, tracks: tracks),
      );
      continue;
    }

    // Нет папки исполнителя: пробуем шаблон `Исполнитель - Название` в именах треков.
    final split = {for (final t in tracks) t: splitArtistTitle(t.title)};
    void retitle(ParsedTrack t) {
      final sp = split[t];
      if (sp != null) {
        t.title = sp.title;
      }
    }

    if (parts.isEmpty) {
      // Россыпь файлов без папки: по группе на каждого найденного исполнителя + группа без исполнителя.
      final byArtist = <String, List<ParsedTrack>>{};
      final display = <String, String>{};
      final unknown = <ParsedTrack>[];
      for (final t in tracks) {
        final sp = split[t];
        if (sp == null) {
          unknown.add(t);
        } else {
          final key = sp.artist.toLowerCase();
          display.putIfAbsent(key, () => sp.artist);
          byArtist.putIfAbsent(key, () => []).add(t);
        }
      }
      final single = byArtist.length + (unknown.isEmpty ? 0 : 1) == 1;
      for (final e in byArtist.entries) {
        e.value.forEach(retitle);
        albums.add(
          ParsedAlbum(
            folder: dir,
            title: 'Без названия',
            artist: display[e.key],
            cover: single ? cover : null,
            tracks: e.value,
          ),
        );
      }
      if (unknown.isNotEmpty) {
        albums.add(ParsedAlbum(folder: dir, title: 'Без названия', cover: single ? cover : null, tracks: unknown));
      }
      continue;
    }

    // Плоская папка `Альбом`: исполнитель определён, только если шаблон подошёл всем трекам и совпал.
    final artists = {for (final sp in split.values) sp?.artist.toLowerCase()};
    String? artist;
    if (artists.length == 1 && artists.first != null) {
      artist = split.values.first!.artist;
      tracks.forEach(retitle);
    }
    albums.add(ParsedAlbum(folder: dir, title: parts.last, artist: artist, cover: cover, tracks: tracks));
  }
  return albums;
}
