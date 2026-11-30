import 'package:flutter/material.dart';

import '../../api/api_client.dart';
import '../../theme.dart';
import '../../widgets/user_avatar.dart';
import '../admin_api.dart';
import '../admin_common.dart';
import '../admin_data.dart';
import '../async_view.dart';

const auditEntityTypes = <(String, String)>[
  ('artist', 'Исполнители'),
  ('album', 'Альбомы'),
  ('track', 'Треки'),
  ('genre', 'Жанры'),
  ('user', 'Пользователи'),
];

String auditTime(DateTime t) {
  final l = t.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${l.year}-${two(l.month)}-${two(l.day)} ${two(l.hour)}:${two(l.minute)}';
}

/// Постраничный список записей журнала с фильтрами. Используется на экране «Журнал» и во вкладках «История».
class AuditPanel extends StatefulWidget {
  const AuditPanel({super.key, required this.api, this.entityType, this.entityId, this.withFilters = false});

  final ApiClient api;
  final String? entityType;
  final String? entityId;

  /// Показать фильтры по типу и админу (экран «Журнал»).
  final bool withFilters;

  @override
  State<AuditPanel> createState() => _AuditPanelState();
}

class _AuditPanelState extends State<AuditPanel> {
  final _items = <AuditEntry>[];
  String? _cursor;
  String? _type;
  String? _adminId;
  bool _loaded = false;
  Object? _error;
  int _gen = 0;
  final _admins = <String, String>{};

  @override
  void initState() {
    super.initState();
    _type = widget.entityType;
    _reload();
  }

  Future<void> _reload() async {
    final gen = ++_gen;
    setState(() {
      _loaded = false;
      _error = null;
    });
    _items.clear();
    _cursor = null;
    await _more(gen);
  }

  Future<void> _more([int? gen]) async {
    final g = gen ?? _gen;
    try {
      final page = await widget.api.adminAudit(entityType: _type, entityId: widget.entityId, adminId: _adminId, cursor: _cursor);
      if (g != _gen) return;
      _items.addAll(page.items);
      _cursor = page.nextCursor;
      for (final e in page.items) {
        final id = e.adminUserId;
        if (id != null) _admins[id] = e.adminName ?? id;
      }
      _error = null;
    } catch (e) {
      if (g != _gen) return;
      _error = e;
    }
    if (mounted && g == _gen) setState(() => _loaded = _error == null);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        if (widget.withFilters)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ChoiceChip(
                  label: const Text('Все типы'),
                  selected: _type == null,
                  onSelected: (_) {
                    _type = null;
                    _reload();
                  },
                ),
                for (final t in auditEntityTypes)
                  ChoiceChip(
                    label: Text(t.$2),
                    selected: _type == t.$1,
                    onSelected: (_) {
                      _type = _type == t.$1 ? null : t.$1;
                      _reload();
                    },
                  ),
                DropdownButton<String?>(
                  key: const ValueKey('audit-admin'),
                  value: _admins.containsKey(_adminId) ? _adminId : null,
                  underline: const SizedBox.shrink(),
                  hint: const Text('Все админы'),
                  items: [
                    const DropdownMenuItem<String?>(value: null, child: Text('Все админы')),
                    for (final a in _admins.entries) DropdownMenuItem<String?>(value: a.key, child: Text(a.value)),
                  ],
                  onChanged: (v) {
                    _adminId = v;
                    _reload();
                  },
                ),
              ],
            ),
          ),
        Expanded(
          child: AsyncView<bool>(
            data: _loaded ? true : null,
            error: _error,
            onRetry: _reload,
            isEmpty: (_) => _items.isEmpty,
            emptyIcon: Icons.history,
            emptyText: 'Записей нет',
            builder: (_) => ListView(
              children: [
                for (final e in _items)
                  ListTile(
                    dense: true,
                    leading: UserAvatar(name: e.adminName, avatarUrl: e.adminAvatarUrl, color: e.adminAvatarColor, size: 28),
                    title: Text('${e.action} · ${e.summary ?? ''}'),
                    subtitle: Text(
                      '${auditTime(e.at)} · ${e.adminName ?? '—'} · ${e.entityType}'
                      '${e.requestId == null ? '' : ' · ${e.requestId}'}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.vize.textSecondary),
                    ),
                  ),
                if (_cursor != null) TextButton(onPressed: _more, child: const Text('Загрузить ещё')),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class AdminAuditScreen extends StatelessWidget {
  const AdminAuditScreen({super.key, required this.api});

  final ApiClient api;

  @override
  Widget build(BuildContext context) =>
      AdminPage(title: 'Журнал', child: AuditPanel(api: api, withFilters: true));
}
