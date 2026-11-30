import 'dart:async';

import 'package:flutter/material.dart';

import '../../api/api_client.dart';
import '../admin_api.dart';
import '../admin_common.dart';
import '../admin_dialogs.dart';
import '../admin_flows.dart';
import '../admin_models.dart';
import '../async_view.dart';

class AdminGenresScreen extends StatefulWidget {
  const AdminGenresScreen({super.key, required this.api});

  final ApiClient api;

  @override
  State<AdminGenresScreen> createState() => _AdminGenresScreenState();
}

class _AdminGenresScreenState extends State<AdminGenresScreen> {
  List<AdminGenre>? _genres;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _genres = await widget.api.adminGenres();
      _error = null;
    } catch (e) {
      _error = e;
    }
    if (mounted) setState(() {});
  }

  Future<void> _create() async {
    if (await formThenConfirm(
      context,
      formTitle: 'Новый жанр',
      fields: {'Название': ''},
      confirmTitle: 'Создать жанр?',
      apply: (v) => widget.api.adminCreateGenre(v['Название']!),
      doneText: 'Жанр создан',
    )) {
      await _load();
    }
  }

  Future<void> _rename(AdminGenre g) async {
    if (await formThenConfirm(
      context,
      formTitle: 'Жанр',
      fields: {'Название': g.name},
      confirmTitle: 'Переименовать жанр?',
      apply: (v) => widget.api.adminRenameGenre(g.id, v['Название']!),
      doneText: 'Сохранено',
    )) {
      await _load();
    }
  }

  Future<void> _delete(AdminGenre g) async {
    final details = g.albumCount + g.trackCount == 0
        ? 'Жанр не используется.'
        : 'Он будет снят у треков: ${g.trackCount}, альбомов: ${g.albumCount}.';
    if (await adminMutate(
      context,
      title: 'Удалить жанр «${g.name}»?',
      details: details,
      confirmLabel: 'Удалить',
      destructive: true,
      action: () => widget.api.adminDeleteGenre(g.id),
      doneText: 'Жанр удалён',
    )) {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AdminPage(
      title: 'Жанры',
      actions: [FilledButton.icon(onPressed: _create, icon: const Icon(Icons.add), label: const Text('Жанр'))],
      child: AsyncView<List<AdminGenre>>(
        data: _genres,
        error: _error,
        onRetry: _load,
        isEmpty: (g) => g.isEmpty,
        emptyIcon: Icons.category_outlined,
        emptyText: 'Жанров пока нет. Они появятся из тегов загруженных файлов или добавьте вручную.',
        emptyAction: FilledButton.icon(onPressed: _create, icon: const Icon(Icons.add), label: const Text('Добавить жанр')),
        builder: (genres) => ListView(
          children: [
            for (final g in genres)
              ListTile(
                title: Text(g.name),
                subtitle: Text('Треков: ${g.trackCount} · альбомов: ${g.albumCount}'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(tooltip: 'Переименовать', icon: const Icon(Icons.edit), onPressed: () => _rename(g)),
                    IconButton(tooltip: 'Удалить', icon: const Icon(Icons.delete_outline), onPressed: () => _delete(g)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
