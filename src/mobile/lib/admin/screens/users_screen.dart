import 'package:flutter/material.dart';

import '../../api/api_client.dart';
import '../../theme.dart';
import '../../widgets/user_avatar.dart';
import '../admin_api.dart';
import '../admin_common.dart';
import '../admin_data.dart';
import '../admin_dialogs.dart';
import '../admin_lists.dart';
import '../async_view.dart';

String formatBytes(int bytes) {
  const mb = 1024 * 1024;
  if (bytes >= 1024 * mb) return '${(bytes / (1024 * mb)).toStringAsFixed(1)} ГБ';
  return '${(bytes / mb).round()} МБ';
}

/// Занятость квоты по более «тесному» из лимитов (байты или файлы), 0..1+.
double quotaFill(AdminQuota q) {
  final b = q.maxBytes > 0 ? q.usedBytes / q.maxBytes : 0.0;
  final f = q.maxFiles > 0 ? q.usedFiles / q.maxFiles : 0.0;
  return b > f ? b : f;
}

class AdminUsersScreen extends StatefulWidget {
  const AdminUsersScreen({super.key, required this.api});

  final ApiClient api;

  @override
  State<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

class _AdminUsersScreenState extends State<AdminUsersScreen> {
  final _items = <AdminUserRow>[];
  AdminListQuery _query = const AdminListQuery();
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
    _items.clear();
    _cursor = null;
    await _more(gen);
  }

  Future<void> _more([int? gen]) async {
    final g = gen ?? _gen;
    try {
      final page = await widget.api.adminUsers(q: _query.q, cursor: _cursor);
      if (g != _gen) return;
      _items.addAll(page.items);
      _cursor = page.nextCursor;
      _error = null;
    } catch (e) {
      if (g != _gen) return;
      _error = e;
    }
    if (mounted && g == _gen) setState(() => _loaded = _error == null);
  }

  Future<void> _editQuota(AdminUserRow u) async {
    const mb = 1024 * 1024;
    final v = await adminForm(
      context,
      title: 'Квота: ${u.label}',
      fields: {'Лимит, МБ': '${u.quota.maxBytes ~/ mb}', 'Лимит файлов': '${u.quota.maxFiles}'},
      specs: {
        'Лимит, МБ': AdminFieldSpec(validator: (s) => s.isEmpty || (int.tryParse(s) ?? -1) > 0 ? null : 'Целое число больше 0'),
        'Лимит файлов': AdminFieldSpec(validator: (s) => s.isEmpty || (int.tryParse(s) ?? -1) > 0 ? null : 'Целое число больше 0'),
      },
    );
    if (v == null || !mounted) return;
    final mbValue = int.tryParse(v['Лимит, МБ']!);
    final files = int.tryParse(v['Лимит файлов']!);
    final ok = await adminMutate(
      context,
      title: 'Изменить квоту пользователя ${u.label}?',
      details: 'Лимит: ${mbValue == null ? 'по умолчанию' : '$mbValue МБ'}\nФайлов: ${files ?? 'по умолчанию'}\nИзменение попадёт в журнал.',
      action: () => widget.api.adminSetQuota(u.id, maxBytes: mbValue == null ? null : mbValue * mb, maxFiles: files),
      doneText: 'Квота сохранена',
    );
    if (ok) await _reload();
  }

  Widget _quotaCell(AdminUserRow u) {
    final fill = quotaFill(u.quota);
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${formatBytes(u.quota.usedBytes)} / ${formatBytes(u.quota.maxBytes)} · файлов ${u.quota.usedFiles}/${u.quota.maxFiles}'
          '${u.quotaOverridden ? ' · индивид.' : ''}',
        ),
        SizedBox(
          width: 180,
          child: LinearProgressIndicator(value: fill.clamp(0, 1).toDouble(), color: fill >= 0.9 ? scheme.error : scheme.primary),
        ),
      ],
    );
  }

  Widget _edit(AdminUserRow u) => IconButton(tooltip: 'Изменить квоту', icon: const Icon(Icons.edit), onPressed: () => _editQuota(u));

  @override
  Widget build(BuildContext context) {
    return AdminPage(
      title: 'Пользователи и квоты',
      child: Column(
        children: [
          AdminListBar(
            hint: 'Поиск по логину или email',
            query: _query,
            onChanged: (q) {
              _query = q;
              _reload();
            },
          ),
          Expanded(
            child: AsyncView<bool>(
              data: _loaded ? true : null,
              error: _error,
              onRetry: _reload,
              isEmpty: (_) => _items.isEmpty,
              emptyIcon: Icons.group_outlined,
              emptyText: 'Пользователи не найдены',
              builder: (_) => AdminDataList<AdminUserRow>(
                items: _items,
                onOpen: (_) {},
                rowActions: _edit,
                footer: _cursor == null ? null : TextButton(onPressed: _more, child: const Text('Загрузить ещё')),
                columns: [
                  AdminColumn(
                    label: 'Пользователь',
                    cell: (u) => Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        UserAvatar(name: u.label, avatarUrl: u.avatarUrl, color: u.avatarColor, size: 32),
                        const SizedBox(width: 12),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [Text(u.label), if (u.email != null) Text(u.email!, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.vize.textSecondary))],
                        ),
                      ],
                    ),
                  ),
                  AdminColumn(label: 'Роль', cell: (u) => Text(u.role)),
                  AdminColumn(label: 'Последний вход', cell: (u) => Text(adminDate(u.lastLoginAt))),
                  AdminColumn(label: 'Квота', cell: _quotaCell),
                ],
                tileBuilder: (u, _) => ListTile(
                  leading: UserAvatar(name: u.label, avatarUrl: u.avatarUrl, color: u.avatarColor, size: 36),
                  title: Text('${u.label} · ${u.role}'),
                  subtitle: Text(
                    '${u.email ?? '—'} · вход ${adminDate(u.lastLoginAt)}\n${formatBytes(u.quota.usedBytes)} / ${formatBytes(u.quota.maxBytes)}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.vize.textSecondary),
                  ),
                  isThreeLine: true,
                  trailing: _edit(u),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
