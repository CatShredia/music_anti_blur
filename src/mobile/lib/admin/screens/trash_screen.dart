import 'dart:async';

import 'package:flutter/material.dart';

import '../../api/api_client.dart';
import '../../theme.dart';
import '../admin_api.dart';
import '../admin_common.dart';
import '../admin_dialogs.dart';
import '../async_view.dart';

// ---------------------------------------------------------------- trash

/// Строка корзины: исполнитель, альбом или трек.
class TrashEntry {
  TrashEntry({required this.kind, required this.id, required this.title, required this.subtitle, required this.deletedAt, required this.purgeAt});

  /// `artists` | `albums` | `tracks` (сегмент пути API).
  final String kind;
  final String id;
  final String title;
  final String subtitle;
  final DateTime deletedAt;
  final DateTime purgeAt;

  String get key => '$kind/$id';

  String get kindLabel => switch (kind) {
        'artists' => 'Исполнитель',
        'albums' => 'Альбом',
        _ => 'Трек',
      };
}

class AdminTrashScreen extends StatefulWidget {
  const AdminTrashScreen({super.key, required this.api});

  final ApiClient api;

  @override
  State<AdminTrashScreen> createState() => _AdminTrashScreenState();
}

class _AdminTrashScreenState extends State<AdminTrashScreen> {
  List<TrashEntry>? _items;
  Object? _error;
  String _kind = 'all';
  String _q = '';
  final _selected = <String>{};
  final _debounce = Debouncer();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final artists = await widget.api.adminDeletedArtists();
      final albums = await widget.api.adminDeletedAlbums();
      final tracks = await widget.api.adminDeletedTracks();
      _items = [
        for (final a in artists)
          TrashEntry(
            kind: 'artists',
            id: a.id,
            title: a.name,
            subtitle: 'альбомов: ${a.albumCount}, треков: ${a.trackCount}',
            deletedAt: a.deletedAt,
            purgeAt: a.purgeAt,
          ),
        for (final a in albums)
          TrashEntry(
            kind: 'albums',
            id: a.id,
            title: a.title,
            subtitle: '${a.artistName} · треков: ${a.trackCount}',
            deletedAt: a.deletedAt,
            purgeAt: a.purgeAt,
          ),
        for (final t in tracks)
          TrashEntry(
            kind: 'tracks',
            id: t.id,
            title: t.title,
            subtitle: '${t.artistName} · ${t.albumTitle}',
            deletedAt: t.deletedAt,
            purgeAt: t.purgeAt,
          ),
      ];
      _error = null;
    } catch (e) {
      _error = e;
    }
    if (!mounted) return;
    _selected.removeWhere((k) => !(_items?.any((e) => e.key == k) ?? false));
    setState(() {});
  }

  List<TrashEntry> get _visible {
    final q = _q.trim().toLowerCase();
    return [
      for (final e in _items ?? const <TrashEntry>[])
        if ((_kind == 'all' || e.kind == _kind) && (q.isEmpty || e.title.toLowerCase().contains(q) || e.subtitle.toLowerCase().contains(q))) e,
    ];
  }

  Future<void> _restore(List<TrashEntry> entries) async {
    if (!await confirmAction(
          context,
          title: entries.length == 1 ? 'Восстановить «${entries.first.title}»?' : 'Восстановить: ${entries.length}?',
          details: 'Объекты вернутся в каталог.',
          confirmLabel: 'Восстановить',
        ) ||
        !mounted) {
      return;
    }
    final result = await runBulk<TrashEntry>(entries, _restoreOne, label: (e) => e.title);
    if (!mounted) return;
    adminToast(context, result.summary);
    await _load();
  }

  Future<void> _restoreOne(TrashEntry e) => switch (e.kind) {
        'artists' => widget.api.adminRestoreArtist(e.id),
        'albums' => widget.api.adminRestoreAlbum(e.id),
        _ => widget.api.adminRestoreTrack(e.id),
      };

  Future<void> _purge(List<TrashEntry> entries) async {
    final single = entries.length == 1;
    final ok = await confirmTyped(
      context,
      title: single ? 'Удалить навсегда «${entries.first.title}»?' : 'Удалить навсегда: ${entries.length}?',
      phrase: single ? entries.first.title : 'УДАЛИТЬ',
      details: 'Файлы и записи будут стёрты без возможности восстановления.',
    );
    if (!ok || !mounted) return;
    final result = await runBulk<TrashEntry>(entries, (e) => widget.api.adminPurge(e.kind, e.id), label: (e) => e.title);
    if (!mounted) return;
    adminToast(context, result.summary);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    final picked = [for (final e in _items ?? const <TrashEntry>[]) if (_selected.contains(e.key)) e];
    final scheme = Theme.of(context).colorScheme;
    return AdminPage(
      title: 'Корзина',
      child: AsyncView<List<TrashEntry>>(
        data: _items,
        error: _error,
        onRetry: _load,
        isEmpty: (i) => i.isEmpty,
        emptyIcon: Icons.delete_outline,
        emptyText: 'Корзина пуста',
        builder: (_) => Column(
          children: [
            TextField(
              decoration: const InputDecoration(hintText: 'Поиск в корзине', prefixIcon: Icon(Icons.search)),
              onChanged: (v) => _debounce.run(() {
                if (mounted) setState(() => _q = v);
              }),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final k in const [('all', 'Все'), ('artists', 'Исполнители'), ('albums', 'Альбомы'), ('tracks', 'Треки')])
                    ChoiceChip(label: Text(k.$2), selected: _kind == k.$1, onSelected: (_) => setState(() => _kind = k.$1)),
                  if (picked.isNotEmpty) ...[
                    Text('Выбрано: ${picked.length}'),
                    FilledButton(onPressed: () => _restore(picked), child: const Text('Восстановить')),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError),
                      onPressed: () => _purge(picked),
                      child: const Text('Удалить навсегда'),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: visible.isEmpty
                  ? const AdminEmptyView(icon: Icons.search_off, text: 'Ничего не найдено')
                  : ListView(
                      children: [
                        for (final e in visible)
                          CheckboxListTile(
                            key: ValueKey(e.key),
                            controlAffinity: ListTileControlAffinity.leading,
                            value: _selected.contains(e.key),
                            onChanged: (v) => setState(() => v == true ? _selected.add(e.key) : _selected.remove(e.key)),
                            title: Text('${e.title}  ·  ${e.kindLabel}'),
                            subtitle: Text(
                              '${e.subtitle} · удалён ${adminDate(e.deletedAt)} · до очистки: ${purgeCountdown(e.purgeAt)}',
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.vize.textSecondary),
                            ),
                            secondary: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                TextButton(onPressed: () => _restore([e]), child: const Text('Восстановить')),
                                IconButton(
                                  tooltip: 'Удалить навсегда',
                                  icon: Icon(Icons.delete_forever_outlined, color: scheme.error),
                                  onPressed: () => _purge([e]),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
