import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../api/api_client.dart';
import '../../catalog/catalog_models.dart';
import '../../catalog/catalog_screens.dart' show CatalogCover;
import '../../widgets/breadcrumbs.dart';
import '../admin_api.dart';
import '../admin_common.dart';
import '../admin_data.dart';
import '../admin_dialogs.dart';
import '../admin_flows.dart';
import '../admin_lists.dart';
import '../admin_models.dart';
import '../async_view.dart';
import '../cover_editor.dart';
import 'artists_screen.dart' show adminFilters, adminSorts;
import 'audit_screen.dart';

// ---------------------------------------------------------------- album: tracks and statuses

class AdminAlbumScreen extends StatefulWidget {
  const AdminAlbumScreen({super.key, required this.api, required this.id});

  final ApiClient api;
  final String id;

  @override
  State<AdminAlbumScreen> createState() => _AdminAlbumScreenState();
}

class _AdminAlbumScreenState extends State<AdminAlbumScreen> {
  AlbumDetail? _album;
  List<AdminTrackRow>? _tracks;
  AdminListQuery _query = const AdminListQuery();
  final _selected = <String>{};
  Object? _error;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  void _schedulePoll() {
    _poll?.cancel();
    if (_tracks?.any((t) => t.status == 'processing') ?? false) {
      _poll = Timer(const Duration(seconds: 3), _refreshTracks);
    }
  }

  Future<void> _load() async {
    try {
      _album = await widget.api.album(widget.id);
      _tracks = await widget.api.adminAlbumTracks(widget.id, query: _query);
      _error = null;
    } catch (e) {
      _error = e;
    }
    if (!mounted) return;
    _selected.removeWhere((id) => !(_tracks?.any((t) => t.id == id) ?? false));
    setState(() {});
    _schedulePoll();
  }

  Future<void> _refreshTracks() async {
    try {
      _tracks = await widget.api.adminAlbumTracks(widget.id, query: _query);
    } catch (_) {}
    if (!mounted) return;
    setState(() {});
    _schedulePoll();
  }

  Future<void> _setQuery(AdminListQuery q) async {
    _query = q;
    await _refreshTracks();
  }

  Future<void> _editGenres() async {
    final album = _album;
    if (album == null) return;
    final ids = await adminPickGenres(context, widget.api, album.genres.map((g) => g.id).toList());
    if (ids == null || !mounted) return;
    if (await adminMutate(
      context,
      title: 'Изменить жанры альбома?',
      details: 'Выбрано жанров: ${ids.length}',
      action: () => widget.api.adminSetAlbumGenres(widget.id, ids),
      doneText: 'Жанры сохранены',
    )) {
      await _load();
    }
  }

  Future<void> _editAlbum() async {
    final album = _album!;
    if (await formThenConfirm(
      context,
      formTitle: 'Альбом',
      fields: {'Название': album.title, 'Год': '${album.year ?? ''}'},
      confirmTitle: 'Сохранить изменения альбома?',
      doneText: 'Сохранено',
      apply: (v) => widget.api.adminUpdateAlbum(
        id: album.id,
        artistId: album.artist.id,
        title: v['Название']!,
        year: int.tryParse(v['Год']!),
        coverObjectKey: album.coverObjectKey,
      ),
    )) {
      await _load();
    }
  }

  Future<void> _cover() async {
    final album = _album!;
    if (await uploadAlbumCover(context, widget.api, albumId: widget.id, albumTitle: album.title)) {
      if (mounted) adminToast(context, 'Обложка загружена');
      await _load();
    }
  }

  Future<void> _deleteAlbum() async {
    final album = _album!;
    if (await deleteAlbumFlow(context, widget.api, id: album.id, title: album.title) && mounted) {
      context.go('/admin/artist/${album.artist.id}');
    }
  }

  Future<void> _addTrack() async {
    final album = _album!;
    final next = (_tracks?.map((t) => t.trackNumber).fold<int>(0, (a, b) => a > b ? a : b) ?? 0) + 1;
    if (await formThenConfirm(
      context,
      formTitle: 'Новый трек',
      fields: {'Название': '', 'Номер': '$next', 'ISRC': ''},
      confirmTitle: 'Создать трек?',
      doneText: 'Трек создан',
      apply: (v) => widget.api.adminCreateTrack(
        albumId: album.id,
        artistId: album.artist.id,
        title: v['Название']!,
        trackNumber: int.tryParse(v['Номер']!) ?? next,
        isrc: v['ISRC']!.isEmpty ? null : v['ISRC'],
      ),
    )) {
      await _load();
    }
  }

  Future<void> _editTrack(AdminTrackRow t) async {
    final album = _album!;
    if (await formThenConfirm(
      context,
      formTitle: 'Трек',
      fields: {'Название': t.title, 'Номер': '${t.trackNumber}', 'ISRC': t.isrc ?? ''},
      confirmTitle: 'Сохранить изменения трека?',
      doneText: 'Сохранено',
      apply: (v) => widget.api.adminUpdateTrack(
        id: t.id,
        albumId: album.id,
        artistId: album.artist.id,
        title: v['Название']!,
        trackNumber: int.tryParse(v['Номер']!) ?? t.trackNumber,
        durationMs: t.durationMs,
        isrc: v['ISRC']!.isEmpty ? null : v['ISRC'],
      ),
    )) {
      await _load();
    }
  }

  Future<void> _upload(AdminTrackRow t) async {
    await pickAndUploadSource(context, widget.api, t.id, trackTitle: t.title);
    if (mounted) await _load();
  }

  // ---- мультивыбор (F3)

  List<AdminTrackRow> get _picked => [for (final t in _tracks ?? const <AdminTrackRow>[]) if (_selected.contains(t.id)) t];

  Future<void> _bulkDelete() async {
    final picked = _picked;
    if (!await confirmAction(
          context,
          title: 'Удалить ${pluralTracks(picked.length)}?',
          details: 'Треки уйдут в корзину на 180 дней.',
          confirmLabel: 'Удалить',
          destructive: true,
        ) ||
        !mounted) {
      return;
    }
    final deleted = <AdminTrackRow>[];
    final result = await runBulk<AdminTrackRow>(
      picked,
      (t) async {
        await widget.api.adminDeleteTrack(t.id);
        deleted.add(t);
      },
      label: (t) => t.title,
    );
    if (!mounted) return;
    _selected.clear();
    showUndo(
      context,
      message: 'Удалено. ${result.summary}',
      undo: () async {
        await runBulk<AdminTrackRow>(deleted, (t) => widget.api.adminRestoreTrack(t.id), label: (t) => t.title);
      },
      onUndone: _load,
    );
    await _load();
  }

  Future<void> _bulkTranscode() async {
    final picked = _picked;
    if (!await confirmAction(
          context,
          title: 'Перекодировать ${pluralTracks(picked.length)}?',
          details: 'Для каждого трека будет запущено перекодирование по загруженному исходнику.',
          confirmLabel: 'Перекодировать',
        ) ||
        !mounted) {
      return;
    }
    final result = await runBulk<AdminTrackRow>(picked, (t) => widget.api.adminRetranscode(t.id), label: (t) => t.title);
    if (!mounted) return;
    adminToast(context, result.summary);
    await _load();
  }

  Future<void> _bulkGenres() async {
    final picked = _picked;
    final ids = await adminPickGenres(context, widget.api, const []);
    if (ids == null || !mounted) return;
    if (!await confirmAction(
          context,
          title: 'Задать жанры для ${pluralTracks(picked.length)}?',
          details: 'Выбрано жанров: ${ids.length}. Текущие жанры этих треков будут заменены.',
        ) ||
        !mounted) {
      return;
    }
    final result = await runBulk<AdminTrackRow>(picked, (t) => widget.api.adminSetTrackGenres(t.id, ids), label: (t) => t.title);
    if (!mounted) return;
    adminToast(context, result.summary);
    await _load();
  }

  Widget _bulkBar() => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Выбрано: ${_selected.length}'),
            OutlinedButton.icon(onPressed: _bulkGenres, icon: const Icon(Icons.category_outlined), label: const Text('Жанры')),
            OutlinedButton.icon(onPressed: _bulkTranscode, icon: const Icon(Icons.refresh), label: const Text('Перекодировать')),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
              onPressed: _bulkDelete,
              icon: const Icon(Icons.delete_outline),
              label: const Text('Удалить'),
            ),
            TextButton(onPressed: () => setState(_selected.clear), child: const Text('Снять выбор')),
          ],
        ),
      );

  Widget _rowActions(AdminTrackRow t) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(tooltip: 'Загрузить файл', icon: const Icon(Icons.upload_file), onPressed: () => _upload(t)),
          IconButton(tooltip: 'Изменить', icon: const Icon(Icons.edit), onPressed: () => _editTrack(t)),
          IconButton(
            tooltip: 'Удалить',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => deleteTrackFlow(context, widget.api, id: t.id, title: t.title, onChanged: _load),
          ),
        ],
      );

  Widget _trackList(List<AdminTrackRow> tracks) => Column(
        children: [
          AdminListBar(
            hint: 'Фильтр и сортировка треков',
            query: _query,
            onChanged: _setQuery,
            filters: adminFilters,
            sorts: adminSorts,
          ),
          if (_selected.isNotEmpty) _bulkBar(),
          Expanded(
            child: tracks.isEmpty
                ? const AdminEmptyView(icon: Icons.music_off_outlined, text: 'Треков нет')
                : AdminDataList<AdminTrackRow>(
                    items: tracks,
                    query: _query,
                    onQueryChanged: _setQuery,
                    onOpen: (t) => context.go('/admin/track/${t.id}'),
                    rowActions: _rowActions,
                    idOf: (t) => t.id,
                    selected: _selected,
                    onSelect: (t, v) => setState(() => v ? _selected.add(t.id) : _selected.remove(t.id)),
                    columns: [
                      AdminColumn(label: '№', numeric: true, cell: (t) => Text('${t.trackNumber}')),
                      AdminColumn(label: 'Название', sortKey: 'name', cell: (t) => Text(t.title)),
                      AdminColumn(label: 'Статус', cell: (t) => StatusBadge(t.status)),
                      AdminColumn(label: 'Качества', cell: (t) => Text(qualityLabel(t))),
                      AdminColumn(label: 'Обновлён', sortKey: 'updated', cell: (t) => Text(adminDate(t.updatedAt))),
                    ],
                    tileBuilder: (t, leading) => ListTile(
                      leading: leading ?? Text('${t.trackNumber}'),
                      title: Text(t.title),
                      subtitle: t.totalRenditions == 0 ? null : Text('${t.readyRenditions}/${t.totalRenditions} качеств'),
                      onTap: () => context.go('/admin/track/${t.id}'),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [StatusBadge(t.status), _rowActions(t)]),
                    ),
                  ),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final album = _album;
    return AdminPage(
      title: album?.title ?? 'Альбом',
      crumbs: [
        const BreadcrumbItem('Каталог', '/admin/catalog'),
        if (album != null) BreadcrumbItem(album.artist.name, '/admin/artist/${album.artist.id}'),
        BreadcrumbItem(album?.title ?? '…'),
      ],
      actions: [
        if (album != null) IconButton(tooltip: 'Изменить', icon: const Icon(Icons.edit), onPressed: _editAlbum),
        if (album != null) OutlinedButton(onPressed: _cover, child: const Text('Обложка')),
        if (album != null)
          OutlinedButton.icon(onPressed: _editGenres, icon: const Icon(Icons.category_outlined), label: Text(adminGenresLabel(album.genres))),
        if (album != null) IconButton(tooltip: 'Удалить альбом', icon: const Icon(Icons.delete_outline), onPressed: _deleteAlbum),
        const SizedBox(width: 8),
        if (album != null) FilledButton.icon(onPressed: _addTrack, icon: const Icon(Icons.add), label: const Text('Трек')),
      ],
      child: AsyncView<AlbumDetail>(
        data: _tracks == null ? null : album,
        error: _error,
        onRetry: _load,
        builder: (album) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (album.coverUrl != null)
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: CatalogCover(coverUrl: album.coverUrl, width: 160, height: 160, icon: Icons.album, iconSize: 48, radius: 8),
              ),
            Expanded(
              child: DefaultTabController(
                length: 2,
                child: Column(
                  children: [
                    const TabBar(tabs: [Tab(text: 'Треки'), Tab(text: 'История')]),
                    const SizedBox(height: 12),
                    Expanded(
                      child: TabBarView(
                        children: [_trackList(_tracks!), AuditPanel(api: widget.api, entityType: 'album', entityId: widget.id)],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
