import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../api/api_client.dart';
import '../../catalog/catalog_screens.dart' show CatalogCover;
import '../admin_api.dart';
import '../admin_common.dart';
import '../admin_data.dart';
import '../admin_flows.dart';
import '../admin_lists.dart';
import '../async_view.dart';

// ---------------------------------------------------------------- catalog: artists and albums

const adminFilters = <(String, String)>[
  ('no_source', 'Без файла'),
  ('failed', 'Ошибки'),
  ('no_cover', 'Без обложки'),
  ('no_genre', 'Без жанра'),
];

const adminSorts = <(String, String)>[('name', 'Название'), ('created', 'Создан'), ('updated', 'Обновлён')];

class AdminArtistsScreen extends StatefulWidget {
  const AdminArtistsScreen({super.key, required this.api, this.albumsTab = false, this.initialFilter});

  final ApiClient api;

  /// Открыть сразу вкладку «Альбомы» (ссылки с дашборда).
  final bool albumsTab;
  final String? initialFilter;

  @override
  State<AdminArtistsScreen> createState() => _AdminArtistsScreenState();
}

class _AdminArtistsScreenState extends State<AdminArtistsScreen> {
  late bool _albums = widget.albumsTab;
  late AdminListQuery _query = AdminListQuery(filter: widget.initialFilter);
  final _artists = <AdminArtistRow>[];
  final _albumRows = <AdminAlbumRow>[];
  String? _cursor;
  bool _loaded = false;
  Object? _error;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final gen = ++_gen;
    setState(() {
      _loaded = false;
      _error = null;
    });
    _artists.clear();
    _albumRows.clear();
    _cursor = null;
    await _more(gen);
  }

  Future<void> _more([int? gen]) async {
    final g = gen ?? _gen;
    try {
      if (_albums) {
        final page = await widget.api.adminAlbums(query: _query, cursor: _cursor);
        if (g != _gen) return;
        _albumRows.addAll(page.items);
        _cursor = page.nextCursor;
      } else {
        final page = await widget.api.adminArtists(query: _query, cursor: _cursor);
        if (g != _gen) return;
        _artists.addAll(page.items);
        _cursor = page.nextCursor;
      }
      _error = null;
    } catch (e) {
      if (g != _gen) return;
      _error = e;
    }
    if (mounted && g == _gen) setState(() => _loaded = _error == null);
  }

  void _setQuery(AdminListQuery q) {
    _query = q;
    _reload();
  }

  Future<void> _create() async {
    if (await formThenConfirm(
      context,
      formTitle: 'Новый исполнитель',
      fields: {'Имя': ''},
      confirmTitle: 'Создать исполнителя?',
      apply: (v) => widget.api.adminCreateArtist(v['Имя']!),
      doneText: 'Исполнитель создан',
    )) {
      await _reload();
    }
  }

  Future<void> _rename(AdminArtistRow a) async {
    if (await formThenConfirm(
      context,
      formTitle: 'Исполнитель',
      fields: {'Имя': a.name},
      confirmTitle: 'Сохранить изменения исполнителя?',
      apply: (v) => widget.api.adminUpdateArtist(a.id, v['Имя']!),
      doneText: 'Сохранено',
    )) {
      await _reload();
    }
  }

  Widget _cover(String? url) => url == null
      ? const Icon(Icons.person_outline)
      : CatalogCover(coverUrl: url, width: 40, height: 40, icon: Icons.person_outline, iconSize: 20, radius: 6);

  Widget _artistActions(AdminArtistRow a) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(tooltip: 'Переименовать', icon: const Icon(Icons.edit), onPressed: () => _rename(a)),
          IconButton(
            tooltip: 'Удалить',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => deleteArtistFlow(context, widget.api, id: a.id, name: a.name, onChanged: _reload),
          ),
        ],
      );

  Widget _albumActions(AdminAlbumRow a) => IconButton(
        tooltip: 'Удалить',
        icon: const Icon(Icons.delete_outline),
        onPressed: () => deleteAlbumFlow(context, widget.api, id: a.id, title: a.title, onChanged: _reload),
      );

  Widget _moreButton() => _cursor == null ? const SizedBox.shrink() : TextButton(onPressed: _more, child: const Text('Загрузить ещё'));

  Widget _artistList() => AdminDataList<AdminArtistRow>(
        items: _artists,
        query: _query,
        onQueryChanged: _setQuery,
        onOpen: (a) => context.go('/admin/artist/${a.id}'),
        rowActions: _artistActions,
        footer: _moreButton(),
        columns: [
          AdminColumn(label: '', cell: (a) => _cover(a.coverUrl)),
          AdminColumn(label: 'Исполнитель', sortKey: 'name', cell: (a) => Text(a.name)),
          AdminColumn(label: 'Альбомов', numeric: true, cell: (a) => Text('${a.albumCount}')),
          AdminColumn(label: 'Треков', numeric: true, cell: (a) => Text('${a.trackCount}')),
          AdminColumn(label: 'Обновлён', sortKey: 'updated', cell: (a) => Text(adminDate(a.updatedAt))),
        ],
        tileBuilder: (a, _) => ListTile(
          leading: _cover(a.coverUrl),
          title: Text(a.name),
          subtitle: Text('Альбомов: ${a.albumCount} · треков: ${a.trackCount}'),
          onTap: () => context.go('/admin/artist/${a.id}'),
          trailing: _artistActions(a),
        ),
      );

  Widget _albumList() => AdminDataList<AdminAlbumRow>(
        items: _albumRows,
        query: _query,
        onQueryChanged: _setQuery,
        onOpen: (a) => context.go('/admin/album/${a.id}'),
        rowActions: _albumActions,
        footer: _moreButton(),
        columns: [
          AdminColumn(label: '', cell: (a) => _cover(a.coverUrl)),
          AdminColumn(label: 'Альбом', sortKey: 'name', cell: (a) => Text(a.title)),
          AdminColumn(label: 'Исполнитель', cell: (a) => Text(a.artistName)),
          AdminColumn(label: 'Треков', numeric: true, cell: (a) => Text('${a.trackCount}')),
          AdminColumn(label: 'Обновлён', sortKey: 'updated', cell: (a) => Text(adminDate(a.updatedAt))),
        ],
        tileBuilder: (a, _) => ListTile(
          leading: _cover(a.coverUrl),
          title: Text(a.title),
          subtitle: Text('${a.artistName} · треков: ${a.trackCount}'),
          onTap: () => context.go('/admin/album/${a.id}'),
          trailing: _albumActions(a),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final isEmpty = _albums ? _albumRows.isEmpty : _artists.isEmpty;
    return AdminPage(
      title: 'Каталог',
      actions: [
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, label: Text('Исполнители')),
            ButtonSegment(value: true, label: Text('Альбомы')),
          ],
          selected: {_albums},
          onSelectionChanged: (s) {
            _albums = s.first;
            _query = AdminListQuery(q: _query.q, filter: _query.filter);
            _reload();
          },
        ),
        if (!_albums) FilledButton.icon(onPressed: _create, icon: const Icon(Icons.add), label: const Text('Исполнитель')),
      ],
      child: Column(
        children: [
          AdminListBar(
            key: ValueKey('bar-$_albums'),
            hint: _albums ? 'Поиск альбомов' : 'Поиск исполнителей',
            query: _query,
            onChanged: _setQuery,
            filters: adminFilters,
            sorts: adminSorts,
          ),
          Expanded(
            child: AsyncView<bool>(
              data: _loaded ? true : null,
              error: _error,
              onRetry: _reload,
              isEmpty: (_) => isEmpty,
              emptyIcon: Icons.library_music_outlined,
              emptyText: _query.q.isNotEmpty || _query.filter != null ? 'Ничего не найдено' : 'Каталог пуст',
              emptyAction: _albums || _query.q.isNotEmpty || _query.filter != null
                  ? null
                  : FilledButton.icon(onPressed: _create, icon: const Icon(Icons.add), label: const Text('Добавить исполнителя')),
              builder: (_) => _albums ? _albumList() : _artistList(),
            ),
          ),
        ],
      ),
    );
  }
}
