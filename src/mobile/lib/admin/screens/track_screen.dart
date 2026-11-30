import 'dart:async';

import 'package:flutter/material.dart';

import '../../api/api_client.dart';
import '../../catalog/catalog_models.dart';
import '../../widgets/breadcrumbs.dart';
import '../admin_api.dart';
import '../admin_common.dart';
import '../admin_dialogs.dart';
import '../admin_models.dart';
import '../async_view.dart';
import 'audit_screen.dart';

// ---------------------------------------------------------------- track: renditions

class AdminTrackScreen extends StatefulWidget {
  const AdminTrackScreen({super.key, required this.api, required this.id});

  final ApiClient api;
  final String id;

  @override
  State<AdminTrackScreen> createState() => _AdminTrackScreenState();
}

class _AdminTrackScreenState extends State<AdminTrackScreen> {
  TrackDetail? _track;
  List<AdminRendition>? _renditions;
  Object? _error;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _load(first: true);
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _editGenres() async {
    final track = _track;
    if (track == null) return;
    final ids = await adminPickGenres(context, widget.api, track.genres.map((g) => g.id).toList());
    if (ids == null || !mounted) return;
    if (await adminMutate(
      context,
      title: 'Изменить жанры трека?',
      details: 'Выбрано жанров: ${ids.length}',
      action: () => widget.api.adminSetTrackGenres(widget.id, ids),
      doneText: 'Жанры сохранены',
    )) {
      await _load(first: true);
    }
  }

  Future<void> _load({bool first = false}) async {
    try {
      if (first) _track = await widget.api.track(widget.id);
      _renditions = await widget.api.adminRenditions(widget.id);
      _error = null;
    } catch (e) {
      if (first || _renditions == null) _error = e;
    }
    if (!mounted) return;
    setState(() {});
    _poll?.cancel();
    if (_renditions?.any((r) => r.isBusy) ?? false) {
      _poll = Timer(const Duration(seconds: 3), _load);
    }
  }

  Future<void> _retry({String? generationId}) async {
    if (await adminMutate(
      context,
      title: 'Перекодировать ${generationId == null ? 'трек' : 'качество'}?',
      details: 'Будет запущено перекодирование по загруженному исходнику.',
      confirmLabel: 'Перекодировать',
      action: () => widget.api.adminRetranscode(widget.id, generationId: generationId),
      doneText: 'Перекодирование запущено',
    )) {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final track = _track;
    final rows = _renditions;
    final hasFailed = rows?.any((r) => r.isFailed) ?? false;
    return AdminPage(
      title: track?.title ?? 'Трек',
      crumbs: [
        const BreadcrumbItem('Каталог', '/admin/catalog'),
        if (track != null) BreadcrumbItem(track.artist.name, '/admin/artist/${track.artist.id}'),
        if (track != null) BreadcrumbItem(track.album.title, '/admin/album/${track.album.id}'),
        BreadcrumbItem(track?.title ?? '…'),
      ],
      actions: [
        OutlinedButton.icon(
          onPressed: () async {
            await pickAndUploadSource(context, widget.api, widget.id, trackTitle: track?.title);
            if (mounted) await _load();
          },
          icon: const Icon(Icons.upload_file),
          label: const Text('Новый файл'),
        ),
        if (track != null)
          OutlinedButton.icon(
            onPressed: _editGenres,
            icon: const Icon(Icons.category_outlined),
            label: Text(adminGenresLabel(track.genres)),
          ),
        const SizedBox(width: 8),
        if (hasFailed)
          FilledButton.icon(onPressed: () => _retry(), icon: const Icon(Icons.refresh), label: const Text('Перекодировать')),
      ],
      child: AsyncView<List<AdminRendition>>(
        data: rows,
        error: _error,
        onRetry: () => _load(first: true),
        builder: (rows) => DefaultTabController(
          length: 2,
          child: Column(
            children: [
              const TabBar(tabs: [Tab(text: 'Качества'), Tab(text: 'История')]),
              const SizedBox(height: 12),
              Expanded(
                child: TabBarView(
                  children: [
                    rows.isEmpty
                        ? const AdminEmptyView(icon: Icons.audio_file_outlined, text: 'Рендиций нет: загрузите исходный файл.')
                        : SingleChildScrollView(
                            child: DataTable(
                              columns: const [
                                DataColumn(label: Text('Качество')),
                                DataColumn(label: Text('Статус')),
                                DataColumn(label: Text('Битрейт')),
                                DataColumn(label: Text('Активна')),
                                DataColumn(label: Text('Ошибка')),
                                DataColumn(label: Text('')),
                              ],
                              rows: [
                                for (final r in rows)
                                  DataRow(cells: [
                                    DataCell(Text(r.code)),
                                    DataCell(StatusBadge(r.status)),
                                    DataCell(Text(r.bitrateKbps == null ? '—' : '${r.bitrateKbps} кбит/с')),
                                    DataCell(Icon(r.isActive ? Icons.check : Icons.remove, size: 18)),
                                    DataCell(Text(r.errorMessage ?? '')),
                                    DataCell(
                                      r.isFailed
                                          ? TextButton(onPressed: () => _retry(generationId: r.generationId), child: const Text('Повторить'))
                                          : const SizedBox.shrink(),
                                    ),
                                  ]),
                              ],
                            ),
                          ),
                    AuditPanel(api: widget.api, entityType: 'track', entityId: widget.id),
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
