import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'account/two_factor_screens.dart';
import 'account/security_models.dart';
import 'admin/admin_screens.dart';
import 'admin/import_manager.dart';
import 'admin/import_runner.dart';
import 'api/api_client.dart';
import 'errors/error_reporter.dart';
import 'main.dart' show LoginScreen;
import 'settings/theme_controller.dart';
import 'theme.dart';

/// Точка входа веб-админки: `flutter run -d chrome -t lib/main_admin.dart`.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final api = ApiClient();
  final reporter = ErrorReporter(app: 'admin', sink: api.reportClientError)..install();
  final themeController = await ThemeController.load();
  runApp(AdminApp(api: api, themeController: themeController, errorReporter: reporter));
}

/// Тема клиента задаёт кнопкам бесконечную минимальную ширину (`Size.fromHeight`) —
/// в строках заголовка и `ListTile` это ломает вёрстку, поэтому в админке сбрасываем её.
ThemeData _adminTheme(ThemeData base) {
  ButtonStyle? compact(ButtonStyle? style) =>
      (style ?? const ButtonStyle()).copyWith(minimumSize: const WidgetStatePropertyAll(Size(0, 40)));
  return base.copyWith(
    filledButtonTheme: FilledButtonThemeData(style: compact(base.filledButtonTheme.style)),
    outlinedButtonTheme: OutlinedButtonThemeData(style: compact(base.outlinedButtonTheme.style)),
    textButtonTheme: TextButtonThemeData(style: compact(base.textButtonTheme.style)),
  );
}

class AdminApp extends StatelessWidget {
  AdminApp({super.key, required this.api, ThemeController? themeController, ErrorReporter? errorReporter})
      : themeController = themeController ?? ThemeController() {
    errorReporter
      ?..messengerKey = _messengerKey
      ..route = () => _router.state.uri.path;
  }

  final _messengerKey = GlobalKey<ScaffoldMessengerState>();

  final ApiClient api;

  /// Переключатель темы внизу rail (F5).
  final ThemeController themeController;

  /// Фоновый импорт живёт над роутером: переходы между экранами его не прерывают.
  late final ImportManager importManager = ImportManager(() => ImportRunner(ApiImportApi(api)));

  late final GoRouter _router = GoRouter(
    initialLocation: '/admin',
    routes: [
      GoRoute(path: '/login', builder: (_, _) => LoginScreen(api: api)),
      // LoginScreen после входа переходит на /home: в админке это дашборд.
      GoRoute(path: '/home', redirect: (_, _) => '/admin'),
      GoRoute(
        path: '/2fa',
        redirect: (_, state) => state.extra is TwoFactorChallenge ? null : '/login',
        builder: (_, state) => TwoFactorLoginScreen(api: api, challenge: state.extra! as TwoFactorChallenge),
      ),
      ShellRoute(
        builder: (_, state, child) => AdminGate(
          api: api,
          child: AdminShell(api: api, location: state.uri.path, themeController: themeController, importManager: importManager, child: child),
        ),
        routes: [
          GoRoute(path: '/admin', builder: (_, _) => AdminDashboardScreen(api: api)),
          GoRoute(
            path: '/admin/catalog',
            builder: (_, s) => AdminArtistsScreen(
              key: ValueKey(s.uri.toString()),
              api: api,
              albumsTab: s.uri.queryParameters['tab'] == 'albums',
              initialFilter: s.uri.queryParameters['filter'],
            ),
          ),
          GoRoute(
            path: '/admin/artist/:id',
            builder: (_, s) => AdminArtistScreen(api: api, id: s.pathParameters['id']!),
          ),
          GoRoute(
            path: '/admin/album/:id',
            builder: (_, s) => AdminAlbumScreen(api: api, id: s.pathParameters['id']!),
          ),
          GoRoute(
            path: '/admin/track/:id',
            builder: (_, s) => AdminTrackScreen(api: api, id: s.pathParameters['id']!),
          ),
          GoRoute(path: '/admin/genres', builder: (_, _) => AdminGenresScreen(api: api)),
          GoRoute(path: '/admin/trash', builder: (_, _) => AdminTrashScreen(api: api)),
          GoRoute(path: '/admin/import', builder: (_, _) => AdminImportScreen(api: api, manager: importManager)),
          GoRoute(path: '/admin/users', builder: (_, _) => AdminUsersScreen(api: api)),
          GoRoute(path: '/admin/audit', builder: (_, _) => AdminAuditScreen(api: api)),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ThemeMode>(
        valueListenable: themeController,
        builder: (_, mode, _) => MaterialApp.router(
          title: 'Music Anti Blur · Админка',
          theme: _adminTheme(VizeTheme.light()),
          darkTheme: _adminTheme(VizeTheme.dark()),
          themeMode: mode,
          scaffoldMessengerKey: _messengerKey,
          routerConfig: _router,
        ),
      );
}
