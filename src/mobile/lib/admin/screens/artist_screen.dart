import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../api/api_client.dart';
import '../../catalog/catalog_screens.dart' show CatalogCover;
import '../../widgets/breadcrumbs.dart';
import '../admin_api.dart';
import '../admin_common.dart';
import '../admin_data.dart';
import '../admin_dialogs.dart';
import '../admin_flows.dart';
import '../admin_lists.dart';
import '../async_view.dart';
import 'artists_screen.dart' show adminFilters, adminSorts;
import 'audit_screen.dart';

// ---------------------------------------------------------------- albums of an artist

class AdminArtistScreen extends StatefulWidget {
  const AdminArtistScreen({super.key, required this.api, required this.id});

  final ApiClient api;
  final String id;

  @override
  State<AdminArtistScreen> createState() => _AdminArtistScreenState();
}

class _AdminArtistScreenState extends State<AdminArtistScreen> {
  AdminArtistDetail? _artist;
  List<AdminAlbumRow>? _albums;
  AdminListQuery _query = const AdminListQuery();
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final artist = await widget.api.adminArtist(widget.id);
      final page = await widget.api.adminAlbums(artistId: widget.id, query: _query, limit: 200);
      _artist = artist;
      _albums = page.items;
      _error = null;
    } catch (e) {
      _error = e;
    }
    if (mounted) setState(() {});
  }

  Future<void> _loadAlbums() async {
    try {
      _albums = (await widget.api.adminAlbums(artistId: widget.id, query: _query, limit: 200)).items;
    } catch (e) {
      if (mounted) adminToast(context, adminErrorText(e));
    }
    if (mounted) setState(() {});
  }

  Future<void> _create() async {
    String? id;
    final v = await adminForm(context, title: 'Новый альбом', fields: {'Название': '', 'Год': ''});
    if (v == null || v['Название']!.isEmpty || !mounted) return;
    final ok = await adminMutate(
      context,
      title: 'Создать альбом?',
      details: 'Название: ${v['Название']}\nГод: ${v['Год']!.isEmpty ? '—' : v['Год']}',
      action: () async => id = await widget.api.adminCreateAlbum(artistId: widget.id, title: v['Название']!, year: int.tryParse(v['Год']!)),
    );
    if (ok && mounted && id != null) context.go('/admin/album/$id');
  }

  Future<void> _rename() async {
    final a = _artist!;
    if (await formThenConfirm(
      context,
      formTitle: 'Исполнитель',
      fields: {'Имя': a.name},
      confirmTitle: 'Сохранить изменения исполнителя?',
      apply: (v) => widget.api.adminUpdateArtist(a.id, v['Имя']!),
      doneText: 'Сохранено',
    )) {
      await _load();
    }
  }

  Future<void> _delete() async {
    final a = _artist!;
    if (await deleteArtistFlow(context, widget.api, id: a.id, name: a.name) && mounted) {
      context.go('/admin/catalog');
    }
  }

  Widget _cover(String? url) => url == null
      ? const Icon(Icons.album)
      : CatalogCover(coverUrl: url, width: 40, height: 40, icon: Icons.album, iconSize: 20, radius: 6);

  Widget _rowActions(AdminAlbumRow a) => IconButton(
        tooltip: 'Удалить',
        icon: const Icon(Icons.delete_outline),
        onPressed: () => deleteAlbumFlow(context, widget.api, id: a.id, title: a.title, onChanged: _loadAlbums),
      );

  @override
  Widget build(BuildContext context) {
    final artist = _artist;
    return AdminPage(
      title: artist?.name ?? 'Исполнитель',
      crumbs: [const BreadcrumbItem('Каталог', '/admin/catalog'), BreadcrumbItem(artist?.name ?? '…')],
      actions: [
        if (artist != null) IconButton(tooltip: 'Изменить', icon: const Icon(Icons.edit), onPressed: _rename),
        if (artist != null) IconButton(tooltip: 'Удалить', icon: const Icon(Icons.delete_outline), onPressed: _delete),
        FilledButton.icon(onPressed: artist == null ? null : _create, icon: const Icon(Icons.add), label: const Text('Альбом')),
      ],
      child: AsyncView<AdminArtistDetail>(
        data: artist,
        error: _error,
        onRetry: _load,
        builder: (a) => DefaultTabController(
          length: 2,
          child: Column(
            children: [
              const TabBar(tabs: [Tab(text: 'Альбомы'), Tab(text: 'История')]),
              const SizedBox(height: 12),
              Expanded(
                child: TabBarView(
                  children: [
                    Column(
                      children: [
                        AdminListBar(
                          hint: 'Поиск альбомов',
                          query: _query,
                          onChanged: (q) {
                            _query = q;
                            _loadAlbums();
                          },
                          filters: adminFilters,
                          sorts: adminSorts,
                        ),
                        Expanded(
                          child: _albums!.isEmpty
                              ? const AdminEmptyView(icon: Icons.album_outlined, text: 'Альбомов нет')
                              : AdminDataList<AdminAlbumRow>(
                                  items: _albums!,
                                  query: _query,
                                  onQueryChanged: (q) {
                                    _query = q;
                                    _loadAlbums();
                                  },
                                  onOpen: (r) => context.go('/admin/album/${r.id}'),
                                  rowActions: _rowActions,
                                  columns: [
                                    AdminColumn(label: '', cell: (r) => _cover(r.coverUrl)),
                                    AdminColumn(label: 'Альбом', sortKey: 'name', cell: (r) => Text(r.title)),
                                    AdminColumn(label: 'Год', numeric: true, cell: (r) => Text('${r.year ?? '—'}')),
                                    AdminColumn(label: 'Треков', numeric: true, cell: (r) => Text('${r.trackCount}')),
                                    AdminColumn(label: 'Обновлён', sortKey: 'updated', cell: (r) => Text(adminDate(r.updatedAt))),
                                  ],
                                  tileBuilder: (r, _) => ListTile(
                                    leading: _cover(r.coverUrl),
                                    title: Text(r.title),
                                    subtitle: Text('${r.year ?? ''}'),
                                    onTap: () => context.go('/admin/album/${r.id}'),
                                    trailing: _rowActions(r),
                                  ),
                                ),
                        ),
                      ],
                    ),
                    AuditPanel(api: widget.api, entityType: 'artist', entityId: widget.id),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
