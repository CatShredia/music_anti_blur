import '../../account/avatar_editor.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../api/api_client.dart';
import '../../settings/theme_controller.dart';
import '../import_manager.dart';

/// Пускает внутрь только роль `admin`: без сессии отправляет на вход, обычному пользователю показывает 403.
class AdminGate extends StatefulWidget {
  const AdminGate({super.key, required this.api, required this.child});

  final ApiClient api;
  final Widget child;

  @override
  State<AdminGate> createState() => _AdminGateState();
}

class _AdminGateState extends State<AdminGate> {
  late final Future<SessionCheck> _me = widget.api.verifySession();

  Future<void> _retry() async {
    setState(() => _meRetry = widget.api.verifySession());
  }

  Future<SessionCheck>? _meRetry;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<SessionCheck>(
      future: _meRetry ?? _me,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        final check = snap.data ?? const SessionCheck(SessionStatus.offline);
        if (check.status == SessionStatus.offline) {
          return Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Сервер недоступен', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: _retry, child: const Text('Повторить')),
                ],
              ),
            ),
          );
        }
        final user = check.user;
        if (user == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) {
              context.go('/login');
            }
          });
          return const Scaffold(body: SizedBox.shrink());
        }
        if (!isAdminRole(user.role)) {
          return Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('403 · нужна роль admin', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () async {
                      await widget.api.logout();
                      if (context.mounted) {
                        context.go('/login');
                      }
                    },
                    child: const Text('Выйти'),
                  ),
                ],
              ),
            ),
          );
        }
        return widget.child;
      },
    );
  }
}

bool isAdminRole(String role) => role == 'admin';

/// Пункты rail: (иконка, подпись, маршрут).
const adminNavItems = <(IconData, String, String)>[
  (Icons.dashboard_outlined, 'Обзор', '/admin'),
  (Icons.library_music, 'Каталог', '/admin/catalog'),
  (Icons.category_outlined, 'Жанры', '/admin/genres'),
  (Icons.drive_folder_upload, 'Импорт', '/admin/import'),
  (Icons.delete_outline, 'Корзина', '/admin/trash'),
  (Icons.group_outlined, 'Пользователи', '/admin/users'),
  (Icons.history, 'Журнал', '/admin/audit'),
];

int adminNavIndex(String location) {
  if (location == '/admin' || location == '/admin/') return 0;
  if (location.startsWith('/admin/genres')) return 2;
  if (location.startsWith('/admin/import')) return 3;
  if (location.startsWith('/admin/trash')) return 4;
  if (location.startsWith('/admin/users')) return 5;
  if (location.startsWith('/admin/audit')) return 6;
  return 1;
}

class AdminShell extends StatefulWidget {
  const AdminShell({super.key, required this.api, required this.location, required this.child, this.themeController, this.importManager});

  final ApiClient api;
  final String location;
  final Widget child;

  /// Переключатель темы внизу rail (если задан).
  final ThemeController? themeController;

  /// Фоновый импорт: индикатор в rail и подтверждение выхода во время передачи файлов.
  final ImportManager? importManager;

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  late final Future<UserDto?> _user = _loadUser();

  Future<UserDto?> _loadUser() async {
    try {
      return await widget.api.ensureMe();
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.themeController;
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            extended: true,
            minExtendedWidth: 232,
            selectedIndex: adminNavIndex(widget.location),
            onDestinationSelected: (i) => context.go(adminNavItems[i].$3),
            destinations: [
              for (final n in adminNavItems) NavigationRailDestination(icon: Icon(n.$1), label: Text(n.$2)),
            ],
            trailing: Expanded(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FutureBuilder<UserDto?>(
                        future: _user,
                        builder: (_, snap) {
                          final u = snap.data;
                          final name = u == null ? (snap.connectionState == ConnectionState.done ? 'Админ' : '…') : (u.login ?? u.email ?? 'Админ');
                          return Padding(
                            padding: const EdgeInsets.only(left: 8, bottom: 8),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                CurrentUserAvatar(api: widget.api, size: 28),
                                const SizedBox(width: 8),
                                Text(name, key: const ValueKey('admin-name')),
                              ],
                            ),
                          );
                        },
                      ),
                      if (controller != null)
                        SizedBox(width: 216, child: FittedBox(fit: BoxFit.scaleDown, child: ThemeModeSelector(controller: controller))),
                      if (widget.importManager != null) ImportIndicator(manager: widget.importManager!),
                      TextButton.icon(
                        icon: const Icon(Icons.logout),
                        label: const Text('Выйти'),
                        onPressed: () async {
                          final manager = widget.importManager;
                          final pending = manager?.pendingTransfers ?? 0;
                          if (pending > 0) {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: Text('Идёт загрузка $pending треков. Выйти и отменить?'),
                                actions: [
                                  TextButton(autofocus: true, onPressed: () => Navigator.pop(ctx, false), child: const Text('Остаться')),
                                  FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Выйти и отменить')),
                                ],
                              ),
                            );
                            if (ok != true) return;
                            manager!.cancelAll();
                          }
                          await widget.api.logout();
                          if (context.mounted) {
                            context.go('/login');
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const VerticalDivider(width: 1),
          Expanded(child: widget.child),
        ],
      ),
    );
  }
}

/// Значок фонового импорта в rail: прогресс и число задач в очереди; клик ведёт в «Импорт».
class ImportIndicator extends StatelessWidget {
  const ImportIndicator({super.key, required this.manager});

  final ImportManager manager;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: manager,
      builder: (context, _) {
        if (!manager.hasActivity) return const SizedBox.shrink();
        final queued = manager.queuedCount;
        final scheme = Theme.of(context).colorScheme;
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: InkWell(
            key: const ValueKey('import-indicator'),
            borderRadius: BorderRadius.circular(8),
            onTap: () => context.go('/admin/import'),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(value: manager.progress, strokeWidth: 3, color: scheme.primary),
                  ),
                  const SizedBox(width: 8),
                  Text(queued > 0 ? 'Импорт · в очереди: $queued' : 'Импорт идёт'),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
