import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:music_anti_blur/api/api_client.dart';
import 'package:music_anti_blur/main.dart';
import 'package:music_anti_blur/theme.dart';

void main() {
  Future<GoRouter> pump(WidgetTester t, String start) async {
    final router = GoRouter(
      initialLocation: '/login',
      routes: [
        GoRoute(
          path: '/login',
          builder: (_, _) => LoginScreen(api: ApiClient()),
        ),
        GoRoute(path: '/forgot', builder: (_, _) => const Text('forgot-page')),
        GoRoute(
          path: '/register',
          builder: (_, _) => const Text('register-page'),
        ),
        GoRoute(path: '/verify', builder: (_, _) => const Text('verify-page')),
      ],
    );
    await t.pumpWidget(
      MaterialApp.router(theme: VizeTheme.dark(), routerConfig: router),
    );
    await t.pumpAndSettle();
    return router;
  }

  testWidgets('login has one FilledButton, links route correctly', (t) async {
    await pump(t, '/login');
    expect(find.byType(FilledButton), findsOneWidget);
    await t.tap(find.text('Забыли пароль?'));
    await t.pumpAndSettle();
    expect(find.text('forgot-page'), findsOneWidget);
  });

  testWidgets('login create account goes to register', (t) async {
    final router = await pump(t, '/login');
    await t.ensureVisible(find.text('Создать аккаунт'));
    await t.tap(find.text('Создать аккаунт'));
    await t.pumpAndSettle();
    expect(find.text('register-page'), findsOneWidget);
    expect(router.state.uri.path, '/register');
  });
}
