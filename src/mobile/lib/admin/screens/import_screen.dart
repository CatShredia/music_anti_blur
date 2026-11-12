import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../api/api_client.dart';
import '../admin_api.dart';
import '../admin_common.dart';
import '../admin_dialogs.dart';
import '../cover_editor.dart';
import '../../theme.dart';
import '../folder_parser.dart';
import '../folder_picker.dart';
import '../import_eta.dart';
import '../import_runner.dart';

// ---------------------------------------------------------------- bulk import

class AdminImportScreen extends StatefulWidget {
  const AdminImportScreen({super.key, required this.api});

  final ApiClient api;

  @override
  State<AdminImportScreen> createState() => _AdminImportScreenState();
}

class _AdminImportScreenState extends State<AdminImportScreen> {
  late final ImportRunner _runner = ImportRunner(ApiImportApi(widget.api));
  List<ParsedAlbum> _albums = [];
  List<ImportItem> _items = [];
  bool _running = false;
  bool _checking = false;

  Future<void> _pick() async {
    List<PickedFile> files;
    if (folderPickSupported) {
      files = await pickFolder();
    } else {
      final picked = await FilePicker.platform.pickFiles(allowMultiple: true, withData: true);
      files = [
        for (final f in picked?.files ?? const <PlatformFile>[])
          PickedFile(path: f.name, size: f.size, read: () async => f.bytes!),
      ];
    }
    if (files.isEmpty || !mounted) return;
    final albums = parseAlbums(files);
    setState(() {
      _albums = albums;
      _items = _runner.plan(albums);
    });
    if (albums.isEmpty) {
      adminToast(context, 'Аудиофайлов не найдено');
      return;
    }
    await _detect();
  }

  Future<void> _detect() async {
    setState(() => _checking = true);
    await _runner.detectDuplicates(_albums);
    if (mounted) setState(() => _checking = false);
  }

  bool get _started => _items.any((i) => i.state != ImportState.waiting);

  List<ParsedAlbum> get _undefined => [for (final a in _albums) if (!a.hasArtist) a];

  Future<bool> _confirmRun() => confirmAction(
        context,
        title: 'Запустить импорт?',
        details: 'Альбомов: ${_albums.length}, треков: ${_items.length}. Будут созданы исполнители, альбомы и треки, файлы загрузятся на сервер.',
        confirmLabel: 'Запустить',
      );

  Future<void> _pickCover(ParsedAlbum album, {bool cropExisting = false}) async {
    Uint8List? jpeg;
    if (cropExisting && album.cover != null) {
      final bytes = await album.cover!.read();
      if (!mounted) return;
      jpeg = await editCover(context, source: bytes, albumTitle: album.title, confirmLabel: 'Использовать');
    } else {
      jpeg = await pickAndEditCover(context, albumTitle: album.title, confirmLabel: 'Использовать');
    }
    if (jpeg == null || !mounted) return;
    setState(() => album.cover = coverAsPickedFile(jpeg!));
  }

  Future<void> _start() async {
    if (!await _confirmRun() || !mounted) return;
    setState(() => _checking = true);
    await _runner.detectDuplicates(_albums);
    if (!mounted) return;
    setState(() {
      _checking = false;
      _items = _runner.plan(_albums);
    });
    await _run();
  }

  Future<void> _run() async {
    setState(() => _running = true);
    await _runner.run(_items, () {
      if (mounted) setState(() {});
    });
    if (mounted) setState(() => _running = false);
  }

  void _assignArtist(ParsedAlbum album, String name) {
    final value = name.trim();
    if (value.isEmpty) return;
    setState(() => album.artist = value);
    unawaited(_detect());
  }

  /// До старта убираем трек из плана, во время работы отменяем только его.
  void _cancelTrack(ImportItem item) {
    if (_running) {
      _runner.cancelItem(item);
      setState(() {});
      return;
    }
    setState(() {
      item.album.tracks.remove(item.track);
      _items.remove(item);
      if (item.album.tracks.isEmpty) _albums.remove(item.album);
    });
  }

  void _excludeAlbum(ParsedAlbum album) {
    if (_running) {
      _runner.cancelAlbum(album);
      setState(() {});
      return;
    }
    setState(() {
      _albums.remove(album);
      _items.removeWhere((i) => i.album == album);
    });
  }

  @override
  Widget build(BuildContext context) {
    final started = _started;
    final resumable = _items.where((i) => i.resumable).length;
    final failed = _items.where((i) => i.state == ImportState.failed).length;
    final done = _items.where((i) => i.state == ImportState.done).length;
    final undefined = _undefined;
    final blocked = undefined.isNotEmpty;
    final scheme = Theme.of(context).colorScheme;
    final overall = _running ? formatEta(_runner.overallEta()) : null;

    final defined = <String, List<ParsedAlbum>>{};
    for (final a in _albums.where((a) => a.hasArtist)) {
      defined.putIfAbsent(a.artist!.trim(), () => []).add(a);
    }

    return AdminPage(
      title: 'Импорт альбомов',
      actions: [
        OutlinedButton.icon(
          onPressed: _running ? null : _pick,
          icon: const Icon(Icons.folder_open),
          label: Text(folderPickSupported ? 'Выбрать папку' : 'Выбрать файлы'),
        ),
        if (_albums.isNotEmpty && !started)
          Tooltip(
            message: blocked ? 'Укажите исполнителя или исключите треки из блока «Не определён исполнитель»' : '',
            child: FilledButton(
              onPressed: _running || _checking || blocked ? null : _start,
              child: const Text('Запустить'),
            ),
          ),
        if (started && resumable > 0 && !_running)
          Tooltip(
            message: blocked ? 'Укажите исполнителя или исключите треки из блока «Не определён исполнитель»' : '',
            child: FilledButton(
              onPressed: blocked
                  ? null
                  : () async {
                      if (await _confirmRun() && mounted) await _run();
                    },
              child: Text('Продолжить ($resumable)'),
            ),
          ),
        if (_running) FilledButton.tonal(onPressed: _runner.cancel, child: const Text('Остановить')),
      ],
      child: _albums.isEmpty
          ? const Text(
              'Выберите папку: «Исполнитель/Альбом/01 - Трек.mp3», обложка cover.jpg рядом. '
              'Без папки исполнителя берётся шаблон имени «Исполнитель - Название». '
              'Названия берутся из имён файлов, теги не читаются.',
            )
          : ListView(
              children: [
                if (started)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Готово: $done из ${_items.length}, ошибок: $failed'
                      '${overall == null ? '' : ' · осталось: $overall'}',
                    ),
                  ),
                if (_checking) const LinearProgressIndicator(),
                if (undefined.isNotEmpty) _undefinedBlock(undefined, scheme),
                for (final e in defined.entries) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 12, bottom: 4),
                    child: Text(e.key, style: Theme.of(context).textTheme.titleMedium),
                  ),
                  for (final album in e.value) _albumCard(album, scheme),
                ],
              ],
            ),
    );
  }

  Widget _undefinedBlock(List<ParsedAlbum> albums, ColorScheme scheme) {
    return Card(
      color: scheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Не определён исполнитель (${albums.fold<int>(0, (n, a) => n + a.tracks.length)} треков)',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(color: scheme.onErrorContainer),
            ),
            const SizedBox(height: 4),
            Text(
              'Укажите исполнителя (поиск по каталогу или новое имя) либо исключите треки. '
              'Пока блок не пуст, запуск недоступен.',
              style: TextStyle(color: scheme.onErrorContainer),
            ),
            for (final album in albums) _albumCard(album, scheme, undefinedBlock: true),
          ],
        ),
      ),
    );
  }

  Widget _albumCard(ParsedAlbum album, ColorScheme scheme, {bool undefinedBlock = false}) {
    final items = _items.where((i) => i.album == album).toList();
    final editable = !_running && !_started;
    final existing = album.existing;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (undefinedBlock)
                  Expanded(
                    child: _ArtistAssign(
                      api: widget.api,
                      enabled: editable,
                      onAssign: (name) => _assignArtist(album, name),
                    ),
                  )
                else
                  Expanded(
                    child: TextFormField(
                      initialValue: album.artist ?? '',
                      enabled: editable,
                      decoration: const InputDecoration(labelText: 'Исполнитель'),
                      onChanged: (v) => album.artist = v.trim().isEmpty ? null : v.trim(),
                      onEditingComplete: _detect,
                    ),
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    initialValue: album.title,
                    enabled: editable,
                    decoration: const InputDecoration(labelText: 'Альбом'),
                    onChanged: (v) => album.title = v.trim(),
                    onEditingComplete: _detect,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: _CoverPreview(file: album.cover),
                ),
                if (editable) ...[
                  TextButton(onPressed: () => _pickCover(album), child: Text(album.cover == null ? 'Выбрать обложку' : 'Заменить')),
                  if (album.cover != null) TextButton(onPressed: () => _pickCover(album, cropExisting: true), child: const Text('Кадрировать')),
                ],
                IconButton(
                  tooltip: 'Исключить альбом',
                  icon: const Icon(Icons.delete_sweep_outlined),
                  onPressed: items.every((i) => i.state == ImportState.done || i.state == ImportState.skipped)
                      ? null
                      : () => _excludeAlbum(album),
                ),
              ],
            ),
            if (existing != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Chip(
                      avatar: const Icon(Icons.warning_amber, size: 18),
                      label: const Text('Уже есть в каталоге'),
                      visualDensity: VisualDensity.compact,
                    ),
                    SegmentedButton<DuplicateMode>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: DuplicateMode.skip, label: Text('Пропустить')),
                        ButtonSegment(value: DuplicateMode.addMissing, label: Text('Добавить недостающие треки')),
                      ],
                      selected: {album.duplicateMode},
                      onSelectionChanged: editable ? (s) => setState(() => album.duplicateMode = s.first) : null,
                    ),
                  ],
                ),
              ),
            for (final item in items) _trackRow(item, scheme),
          ],
        ),
      ),
    );
  }

  Widget _trackRow(ImportItem item, ColorScheme scheme) {
    final eta = _running && (item.state == ImportState.uploading || item.state == ImportState.processing)
        ? 'осталось ${formatEta(_runner.itemEta(item))}'
        : null;
    final canCancel = !_started || (_running && item.state != ImportState.done && item.state != ImportState.skipped);
    return ListTile(
      dense: true,
      leading: Text('${item.track.number}'),
      title: Text(item.track.title),
      subtitle: item.error != null
          ? Text(item.error!, style: TextStyle(color: scheme.error))
          : eta == null
              ? null
              : Text(eta),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 140,
            child: item.state == ImportState.uploading
                ? LinearProgressIndicator(value: item.progress)
                : Text(_importLabel(item.state), textAlign: TextAlign.end),
          ),
          IconButton(
            tooltip: !_started ? 'Убрать из импорта' : 'Отменить трек',
            icon: const Icon(Icons.close, size: 18),
            onPressed: canCancel ? () => _cancelTrack(item) : null,
          ),
        ],
      ),
    );
  }

  String _importLabel(ImportState s) => switch (s) {
        ImportState.waiting => 'ожидает',
        ImportState.creating => 'создаю',
        ImportState.uploading => 'загрузка',
        ImportState.processing => 'обработка',
        ImportState.done => 'готово',
        ImportState.failed => 'ошибка',
        ImportState.cancelled => 'отменён',
        ImportState.skipped => 'пропущен',
      };
}

/// Поле выбора исполнителя: подсказки из каталога (`adminSearch`) или свободный ввод нового имени.
class _ArtistAssign extends StatefulWidget {
  const _ArtistAssign({required this.api, required this.enabled, required this.onAssign});

  final ApiClient api;
  final bool enabled;
  final void Function(String name) onAssign;

  @override
  State<_ArtistAssign> createState() => _ArtistAssignState();
}

class _ArtistAssignState extends State<_ArtistAssign> {
  TextEditingController? _controller;
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<Iterable<String>> _options(String query) {
    final q = query.trim();
    final completer = Completer<Iterable<String>>();
    _debounce?.cancel();
    if (q.length < 2) {
      return Future.value(const []);
    }
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      try {
        final found = await widget.api.adminSearch(q);
        completer.complete([for (final r in found) if (r.type == 'artist') r.title]);
      } catch (_) {
        completer.complete(const []);
      }
    });
    return completer.future.timeout(const Duration(seconds: 5), onTimeout: () => const []);
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Autocomplete<String>(
            optionsBuilder: (v) => _options(v.text),
            onSelected: widget.onAssign,
            fieldViewBuilder: (context, controller, focusNode, onSubmitted) {
              _controller = controller;
              return TextField(
                controller: controller,
                focusNode: focusNode,
                enabled: widget.enabled,
                decoration: const InputDecoration(labelText: 'Исполнитель (не определён)'),
                onSubmitted: widget.onAssign,
              );
            },
          ),
        ),
        IconButton(
          tooltip: 'Назначить исполнителя',
          icon: const Icon(Icons.check),
          onPressed: widget.enabled ? () => widget.onAssign(_controller?.text ?? '') : null,
        ),
      ],
    );
  }
}

/// Превью обложки альбома в карточке импорта (найденной cover.jpg или выбранной).
class _CoverPreview extends StatelessWidget {
  const _CoverPreview({required this.file});

  final PickedFile? file;

  @override
  Widget build(BuildContext context) {
    final f = file;
    if (f == null) {
      return Icon(Icons.image_not_supported_outlined, color: context.vize.textSecondary);
    }
    return FutureBuilder<Uint8List>(
      future: f.read(),
      builder: (_, snap) => ClipRRect(
        borderRadius: BorderRadius.circular(VizeRadii.cover),
        child: SizedBox(
          width: 48,
          height: 48,
          child: snap.hasData
              ? Image.memory(snap.data!, fit: BoxFit.cover, errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined))
              : const SizedBox.shrink(),
        ),
      ),
    );
  }
}
