import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_anti_blur/admin/folder_parser.dart';
import 'package:music_anti_blur/admin/import_runner.dart';
import 'package:music_anti_blur/admin/source_uploader.dart';
import 'package:music_anti_blur/catalog/catalog_models.dart';
import 'package:music_anti_blur/overrides/override_models.dart';

PickedFile _file(String path, {int size = 100}) =>
    PickedFile(path: path, size: size, read: () async => Uint8List(1));

ParsedAlbum _album(String title, List<String> tracks, {String? artist = 'Band'}) => ParsedAlbum(
      folder: title,
      title: title,
      artist: artist,
      tracks: [
        for (var i = 0; i < tracks.length; i++)
          ParsedTrack(file: _file('$title/${tracks[i]}.mp3'), number: i + 1, title: tracks[i]),
      ],
    );

PrivateUploadStatus _ready() => PrivateUploadStatus(generationId: 'g', status: 'ready', isActive: true);

class FakeImportApi implements ImportApi {
  final created = <String>[];
  final albums = <String>[];
  List<SearchItem> searchResult = [];
  List<String> existingTracks = [];
  void Function()? onCreateAlbum;
  var _n = 0;

  @override
  Future<List<({String id, String name})>> artists() async => [];

  @override
  Future<String> createArtist(String name) async => 'artist-${_n++}';

  @override
  Future<String> createAlbum({required String artistId, required String title}) async {
    albums.add(title);
    onCreateAlbum?.call();
    return 'album-${_n++}';
  }

  @override
  Future<void> uploadCover({
    required String albumId,
    required List<int> bytes,
    required String fileName,
    required String contentType,
  }) async {}

  @override
  Future<String> createTrack({
    required String albumId,
    required String artistId,
    required String title,
    required int trackNumber,
  }) async {
    created.add(title);
    return 'track-$title';
  }

  @override
  Future<List<SearchItem>> search(String query) async => searchResult;

  @override
  Future<List<String>> albumTrackTitles(String albumId) async => existingTracks;
}

typedef UploadBehavior = Future<PrivateUploadStatus> Function(String trackId, CancelToken token);

class FakeUploader implements TrackUploader {
  FakeUploader(this.behavior);

  UploadBehavior behavior;
  final started = <String>[];

  @override
  Future<PrivateUploadStatus> upload({
    required String trackId,
    required String fileName,
    required Uint8List bytes,
    void Function(String status, double progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    started.add(trackId);
    onProgress?.call('загрузка', 0.5);
    return behavior(trackId, cancelToken!);
  }
}

/// Загрузка, которая висит, пока её не отменят (как PUT части).
Future<PrivateUploadStatus> hang(String id, CancelToken token) async {
  await token.whenCancel;
  throw UploadCancelled();
}

Future<void> pumpAsync() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  group('cancel all', () {
    test('stops in-flight uploads, keeps unstarted waiting, resume finishes the rest', () async {
      final api = FakeImportApi();
      final uploader = FakeUploader(hang);
      final runner = ImportRunner(api, uploader: uploader, trackConcurrency: 2);
      final items = runner.plan([
        _album('A', ['t1', 't2', 't3']),
      ]);

      final run = runner.run(items, () {});
      await pumpAsync();
      expect(uploader.started.length, 2);
      runner.cancel();
      await run;

      expect(items.map((i) => i.state), [ImportState.cancelled, ImportState.cancelled, ImportState.waiting]);
      expect(items.every((i) => i.error == null), isTrue);
      expect(items.where((i) => i.resumable).length, 3);

      uploader.behavior = (id, token) async => _ready();
      await runner.run(items, () {});
      expect(items.every((i) => i.state == ImportState.done), isTrue);
      expect(api.albums, ['A'], reason: 'album is not created twice');
      expect(api.created.toSet().length, 3, reason: 'tracks are reused on resume');
    });

    test('a cancel pressed while albums are being created is not lost', () async {
      final api = FakeImportApi();
      final uploader = FakeUploader((id, token) async => _ready());
      final runner = ImportRunner(api, uploader: uploader);
      api.onCreateAlbum = runner.cancel;
      final items = runner.plan([
        _album('A', ['t1']),
        _album('B', ['t2']),
      ]);

      await runner.run(items, () {});

      expect(uploader.started, isEmpty);
      expect(api.albums, ['A'], reason: 'second album is not created after cancel');
      expect(items.every((i) => i.state == ImportState.waiting), isTrue);

      api.onCreateAlbum = null;
      await runner.run(items, () {});
      expect(items.every((i) => i.state == ImportState.done), isTrue);
    });

    test('cancel during processing marks item cancelled and resumable', () async {
      final api = FakeImportApi();
      final runner = ImportRunner(api, uploader: FakeUploader(hang));
      final items = runner.plan([
        _album('A', ['t1']),
      ]);
      final run = runner.run(items, () {});
      await pumpAsync();
      runner.cancel();
      await run;
      expect(items.single.state, ImportState.cancelled);
      expect(items.single.resumable, isTrue);
    });
  });

  group('cancel single', () {
    test('one of three tracks is cancelled, the other two finish', () async {
      final api = FakeImportApi();
      final uploader = FakeUploader((id, token) async {
        if (id == 'track-t2') {
          return hang(id, token);
        }
        return _ready();
      });
      final runner = ImportRunner(api, uploader: uploader, trackConcurrency: 3);
      final items = runner.plan([
        _album('A', ['t1', 't2', 't3']),
      ]);
      final run = runner.run(items, () {});
      await pumpAsync();
      runner.cancelItem(items[1]);
      await run;
      expect(items.map((i) => i.state), [ImportState.done, ImportState.cancelled, ImportState.done]);
    });

    test('cancelAlbum affects only that album', () async {
      final api = FakeImportApi();
      final uploader = FakeUploader((id, token) async => id.startsWith('track-a') ? hang(id, token) : _ready());
      final runner = ImportRunner(api, uploader: uploader, trackConcurrency: 4);
      final items = runner.plan([
        _album('A', ['a1', 'a2']),
        _album('B', ['b1']),
      ]);
      final run = runner.run(items, () {});
      await pumpAsync();
      runner.cancelAlbum(items.first.album);
      await run;
      expect(items.map((i) => i.state), [ImportState.cancelled, ImportState.cancelled, ImportState.done]);
    });
  });

  group('duplicates', () {
    SearchItem found(String title, String artist) =>
        SearchItem(type: 'album', id: 'old', title: title, subtitle: artist, rank: 1);

    test('skip mode creates nothing', () async {
      final api = FakeImportApi()..searchResult = [found('a', 'band')];
      final runner = ImportRunner(api, uploader: FakeUploader((id, token) async => _ready()));
      final album = _album('A', ['t1']);
      await runner.detectDuplicates([album]);
      expect(album.existing?.id, 'old');
      final items = runner.plan([album]);
      await runner.run(items, () {});
      expect(items.single.state, ImportState.skipped);
      expect(api.albums, isEmpty);
      expect(api.created, isEmpty);
    });

    test('add missing uploads only absent tracks into existing album', () async {
      final api = FakeImportApi()
        ..searchResult = [found('A', 'Band')]
        ..existingTracks = ['T1'];
      final runner = ImportRunner(api, uploader: FakeUploader((id, token) async => _ready()));
      final album = _album('A', ['t1', 't2']);
      await runner.detectDuplicates([album]);
      album.duplicateMode = DuplicateMode.addMissing;
      final items = runner.plan([album]);
      await runner.run(items, () {});
      expect(items.map((i) => i.state), [ImportState.skipped, ImportState.done]);
      expect(api.albums, isEmpty);
      expect(api.created, ['t2']);
    });

    test('album subtitle is the artist name: a longer artist name containing ours is not a duplicate', () async {
      final api = FakeImportApi()..searchResult = [found('A', 'Band Of Horses')];
      final runner = ImportRunner(api, uploader: FakeUploader((id, token) async => _ready()));
      final album = _album('A', ['t1']);
      await runner.detectDuplicates([album]);
      expect(album.existing, isNull);
    });

    test('other artist or deleted album is not a duplicate', () async {
      final api = FakeImportApi()
        ..searchResult = [
          found('A', 'Someone Else'),
          SearchItem(type: 'album', id: 'x', title: 'A', subtitle: 'Band', rank: 1, deleted: true),
        ];
      final runner = ImportRunner(api, uploader: FakeUploader((id, token) async => _ready()));
      final album = _album('A', ['t1']);
      await runner.detectDuplicates([album]);
      expect(album.existing, isNull);
    });
  });

  test('album without artist fails instead of creating an unknown artist', () async {
    final api = FakeImportApi();
    final runner = ImportRunner(api, uploader: FakeUploader((id, token) async => _ready()));
    final items = runner.plan([_album('A', ['t1'], artist: null)]);
    await runner.run(items, () {});
    expect(items.single.state, ImportState.failed);
    expect(api.albums, isEmpty);
  });
}
