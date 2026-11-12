import '../../account/avatar_editor.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../api/api_client.dart';
import '../../settings/theme_controller.dart';

/// Пускает внутрь только роль `admin`: без сессии отправляет на вход, обычному пользователю показывает 403.
class AdminGate extends StatefulWidget {
  const AdminGate({super.key, required this.api, required this.child});

  final ApiClient api;
  final Widget child;

  @override
  State<AdminGate> createState() => _AdminGateState();
}

class _AdminGateState extends State<AdminGate> {
  late final Future<UserDto?> _me = _load();

  Future<UserDto?> _load() async {
    if (!await widget.api.hasSession()) {
      return null;
    }
    try {
      return await widget.api.me();
    } on ApiException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<UserDto?>(
      future: _me,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        final user = snap.data;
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
  const AdminShell({super.key, required this.api, required this.location, required this.child, this.themeController});

  final ApiClient api;
  final String location;
  final Widget child;

  /// Переключатель темы внизу rail (если задан).
  final ThemeController? themeController;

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
                      TextButton.icon(
                        icon: const Icon(Icons.logout),
                        label: const Text('Выйти'),
                        onPressed: () async {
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
