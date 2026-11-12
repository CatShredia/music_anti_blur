import 'package:flutter/foundation.dart';

import 'folder_parser.dart';
import 'import_runner.dart';
import 'unload_guard.dart';

/// Одна загрузка: выбранные папка/файлы со своим планом, раннером и статусом в очереди.
class ImportJob {
  ImportJob({required this.id, required this.runner, required this.albums}) {
    items = runner.plan(albums);
  }

  final int id;
  final ImportRunner runner;
  final List<ParsedAlbum> albums;
  late List<ImportItem> items;

  bool queued = false;
  bool running = false;
  bool checking = false;

  bool get started => items.any((i) => i.state != ImportState.waiting);
  bool get locked => queued || running;
  int get resumable => items.where((i) => i.resumable).length;
  int get done => items.where((i) => i.state == ImportState.done).length;
  int get failed => items.where((i) => i.state == ImportState.failed).length;
  bool get hasUndefinedArtist => albums.any((a) => !a.hasArtist);

  /// Всё завершено (готово или пропущено), продолжать нечего.
  bool get finished => items.isNotEmpty && items.every((i) => i.state == ImportState.done || i.state == ImportState.skipped);

  /// Файлы ещё не переданы на сервер: ждут, создаются или грузятся.
  int get pendingTransfers => (queued || running)
      ? items.where((i) => i.state == ImportState.waiting || i.state == ImportState.creating || i.state == ImportState.uploading).length
      : 0;

  void replanItems() => items = runner.plan(albums);
}

/// Долгоживущий сервис импорта (один на AdminApp): список задач и очередь,
/// одновременно выполняется одна задача, остальные ждут.
class ImportManager extends ChangeNotifier {
  ImportManager(this._runnerFactory);

  final ImportRunner Function() _runnerFactory;
  final List<ImportJob> _jobs = [];
  int _seq = 0;
  bool _pumping = false;
  bool _disposed = false;

  List<ImportJob> get jobs => List.unmodifiable(_jobs);
  ImportJob? get current {
    for (final j in _jobs) {
      if (j.running) return j;
    }
    return null;
  }

  int get queuedCount => _jobs.where((j) => j.queued).length;
  bool get hasActivity => _jobs.any((j) => j.locked);

  /// Сколько треков ещё не передано на сервер (по запущенным и стоящим в очереди задачам).
  int get pendingTransfers => _jobs.fold(0, (n, j) => n + j.pendingTransfers);

  /// Прогресс по активным задачам, 0..1.
  double get progress {
    var total = 0, done = 0;
    for (final j in _jobs.where((j) => j.locked)) {
      total += j.items.length;
      done += j.items.where((i) => i.state == ImportState.done || i.state == ImportState.skipped).length;
    }
    return total == 0 ? 0 : done / total;
  }

  ImportJob add(List<ParsedAlbum> albums) {
    final job = ImportJob(id: ++_seq, runner: _runnerFactory(), albums: albums);
    _jobs.add(job);
    changed();
    return job;
  }

  /// Ищет дубли в каталоге для задачи.
  Future<void> detect(ImportJob job) async {
    job.checking = true;
    changed();
    await job.runner.detectDuplicates(job.albums);
    job.checking = false;
    changed();
  }

  /// Ставит задачу в очередь (повторно — «Продолжить»); стартует сразу, если очередь свободна.
  Future<void> enqueue(ImportJob job) async {
    if (job.locked) return;
    await detect(job);
    job.replanItemsIfNotStarted();
    job.queued = true;
    changed();
    await _pump();
  }

  /// Остановка: идущая задача отменяется как «Остановить», стоящая в очереди возвращается в черновик.
  void cancel(ImportJob job) {
    if (job.running) {
      job.runner.cancel();
    } else if (job.queued) {
      job.queued = false;
      changed();
    }
  }

  /// Исключает задачу из списка (идущую сперва отменяет).
  void remove(ImportJob job) {
    if (job.running) job.runner.cancel();
    job.queued = false;
    _jobs.remove(job);
    changed();
  }

  void cancelAll() {
    for (final j in _jobs.toList()) {
      cancel(j);
    }
  }

  void removeFinished() {
    _jobs.removeWhere((j) => !j.locked && j.finished);
    changed();
  }

  void changed() {
    setUnloadGuard(pendingTransfers > 0);
    if (!_disposed) notifyListeners();
  }

  Future<void> _pump() async {
    if (_pumping) return;
    _pumping = true;
    try {
      while (true) {
        final next = _jobs.where((j) => j.queued).firstOrNull;
        if (next == null) break;
        next.queued = false;
        next.running = true;
        changed();
        try {
          await next.runner.run(next.items, changed);
        } catch (e) {
          // Ошибки треков фиксируются в ImportItem; сбой всего прогона (например,
          // не загрузился список исполнителей) показываем на незавершённых треках.
          for (final i in next.items) {
            if (i.state == ImportState.waiting || i.state == ImportState.creating || i.state == ImportState.uploading) {
              i.state = ImportState.failed;
              i.error = describeError(e);
            }
          }
        }
        next.running = false;
        changed();
      }
    } finally {
      _pumping = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    setUnloadGuard(false);
    super.dispose();
  }
}

extension on ImportJob {
  void replanItemsIfNotStarted() {
    if (!started) replanItems();
  }
}
