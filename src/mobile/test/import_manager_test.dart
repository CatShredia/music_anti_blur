import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:music_anti_blur/admin/folder_parser.dart';
import 'package:music_anti_blur/api/api_client.dart';
import 'package:music_anti_blur/admin/import_manager.dart';
import 'package:music_anti_blur/admin/import_runner.dart';
import 'package:music_anti_blur/admin/screens/shell.dart';
import 'package:music_anti_blur/admin/source_uploader.dart';
import 'package:music_anti_blur/catalog/catalog_models.dart';
import 'package:music_anti_blur/overrides/override_models.dart';
import 'package:music_anti_blur/theme.dart';

PickedFile _file(String path) => PickedFile(path: path, size: 100, read: () async => Uint8List(1));

ParsedAlbum _album(String title, List<String> tracks) => ParsedAlbum(
      folder: title,
      title: title,
      artist: 'Band',
      tracks: [
        for (var i = 0; i < tracks.length; i++)
          ParsedTrack(file: _file('$title/${tracks[i]}.mp3'), number: i + 1, title: tracks[i]),
      ],
    );

class _Api implements ImportApi {
  var _n = 0;
  @override
  Future<List<({String id, String name})>> artists() async => [];
  @override
  Future<String> createArtist(String name) async => 'artist-${_n++}';
  @override
  Future<String> createAlbum({required String artistId, required String title}) async => 'album-${_n++}';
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
  }) async =>
      'track-$title';
  @override
  Future<List<SearchItem>> search(String query) async => [];
  @override
  Future<List<String>> albumTrackTitles(String albumId) async => [];
}

/// Список исполнителей недоступен (например, API отвечает 400).
class _BrokenApi extends _Api {
  @override
  Future<List<({String id, String name})>> artists() async => throw ApiException(400, 'validation_failed', 'x', errors: {'limit': ['limit_range']});
}

/// Загрузка ждёт ручного завершения (или отмены).
class _Uploader implements TrackUploader {
  final gates = <String, Completer<void>>{};
  final started = <String>[];

  void finish(String id) => gates[id]!.complete();

  @override
  Future<PrivateUploadStatus> upload({
    required String trackId,
    required String fileName,
    required Uint8List bytes,
    void Function(String status, double progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    started.add(trackId);
    final gate = gates[trackId] = Completer<void>();
    onProgress?.call('загрузка', 0.5);
    await Future.any([gate.future, cancelToken!.whenCancel]);
    if (cancelToken.isCancelled) throw UploadCancelled();
    return PrivateUploadStatus(generationId: 'g', status: 'ready', isActive: true);
  }
}

Future<void> _pump() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  late _Uploader uploader;
  late ImportManager manager;

  setUp(() {
    uploader = _Uploader();
    manager = ImportManager(() => ImportRunner(_Api(), uploader: uploader, trackConcurrency: 1));
  });

  test('a failure of the whole run is shown on the tracks instead of being swallowed', () async {
    final broken = ImportManager(() => ImportRunner(_BrokenApi(), uploader: uploader, trackConcurrency: 1));
    final job = broken.add([_album('A', ['a1', 'a2'])]);
    await broken.enqueue(job);
    expect(job.running, isFalse);
    expect(job.failed, 2);
    expect(job.items.first.error, contains('Некорректный размер страницы'));
    expect(broken.pendingTransfers, 0);
  });

  test('second job starts only after the first finishes', () async {
    final a = manager.add([_album('A', ['a1'])]);
    final b = manager.add([_album('B', ['b1'])]);
    unawaited(manager.enqueue(a));
    await _pump();
    unawaited(manager.enqueue(b));
    await _pump();
    expect(a.running, isTrue);
    expect(b.queued, isTrue);
    expect(uploader.started, ['track-a1']);
    expect(manager.queuedCount, 1);

    uploader.finish('track-a1');
    await _pump();
    expect(a.finished, isTrue);
    expect(b.running, isTrue);
    uploader.finish('track-b1');
    await _pump();
    expect(b.finished, isTrue);
    expect(manager.hasActivity, isFalse);
  });

  test('a job can be added while another is running', () async {
    final a = manager.add([_album('A', ['a1'])]);
    unawaited(manager.enqueue(a));
    await _pump();
    final b = manager.add([_album('B', ['b1'])]);
    expect(manager.jobs, [a, b]);
    expect(a.running, isTrue);
    expect(b.queued, isFalse);
    expect(b.started, isFalse);
    manager.cancelAll();
    await _pump();
  });

  test('a queued job can be cancelled and removed from the queue', () async {
    final a = manager.add([_album('A', ['a1'])]);
    final b = manager.add([_album('B', ['b1'])]);
    unawaited(manager.enqueue(a));
    await _pump();
    unawaited(manager.enqueue(b));
    await _pump();
    manager.cancel(b);
    expect(b.queued, isFalse);
    manager.remove(b);
    expect(manager.jobs, [a]);
    uploader.finish('track-a1');
    await _pump();
    expect(uploader.started, ['track-a1']);
  });

  test('cancelling the running job lets the next one start; resume finishes the rest', () async {
    final a = manager.add([_album('A', ['a1'])]);
    final b = manager.add([_album('B', ['b1'])]);
    unawaited(manager.enqueue(a));
    await _pump();
    unawaited(manager.enqueue(b));
    await _pump();
    manager.cancel(a);
    await _pump();
    expect(a.items.single.state, ImportState.cancelled);
    expect(b.running, isTrue);
    uploader.finish('track-b1');
    await _pump();
    unawaited(manager.enqueue(a));
    await _pump();
    uploader.finish('track-a1');
    await _pump();
    expect(a.finished, isTrue);
  });

  test('pendingTransfers counts untransferred tracks only', () async {
    final a = manager.add([_album('A', ['a1', 'a2'])]);
    expect(manager.pendingTransfers, 0);
    unawaited(manager.enqueue(a));
    await _pump();
    expect(manager.pendingTransfers, 2);
    manager.cancelAll();
    await _pump();
    expect(manager.pendingTransfers, 0);
  });

  testWidgets('state survives re-creation of the screen (manager is long-lived)', (t) async {
    final a = manager.add([_album('A', ['a1'])]);
    unawaited(manager.enqueue(a));
    await t.runAsync(_pump);
    for (var i = 0; i < 2; i++) {
      await t.pumpWidget(
        MaterialApp(
          home: ListenableBuilder(
            listenable: manager,
            builder: (_, _) => Text('jobs ${manager.jobs.length} run ${manager.current?.id}'),
          ),
        ),
      );
      expect(find.text('jobs 1 run ${a.id}'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    }
    manager.cancelAll();
    await t.runAsync(_pump);
  });

  testWidgets('rail indicator shows queue size and opens the import page', (t) async {
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => Scaffold(body: ImportIndicator(manager: manager))),
        GoRoute(path: '/admin/import', builder: (_, _) => const Text('import page')),
      ],
    );
    await t.pumpWidget(MaterialApp.router(theme: VizeTheme.light(), routerConfig: router));
    expect(find.byKey(const ValueKey('import-indicator')), findsNothing);

    final a = manager.add([_album('A', ['a1'])]);
    final b = manager.add([_album('B', ['b1'])]);
    unawaited(manager.enqueue(a));
    await t.runAsync(_pump);
    unawaited(manager.enqueue(b));
    await t.runAsync(_pump);
    await t.pump();
    expect(find.text('Импорт · в очереди: 1'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('import-indicator')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('import page'), findsOneWidget);
    manager.cancelAll();
    await t.runAsync(_pump);
  });
}
