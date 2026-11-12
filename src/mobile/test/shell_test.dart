import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:music_anti_blur/api/api_client.dart';
import 'package:music_anti_blur/catalog/home_widgets.dart';
import 'package:music_anti_blur/settings/profile_widgets.dart';
import 'package:music_anti_blur/shell/app_shell.dart';
import 'package:music_anti_blur/theme.dart';
import 'package:music_anti_blur/widgets.dart';

class _Tab extends StatelessWidget {
  const _Tab(this.name, {this.artist = false, this.avatar = false});
  final String name;
  final bool artist;
  final bool avatar;

  @override
  Widget build(BuildContext context) => VizeScaffold(
        body: ListView(
          children: [
            if (avatar) ProfileAvatarButton(api: ApiClient(baseUrl: 'http://fake')),
            for (var i = 0; i < 60; i++) SizedBox(height: 48, child: Text('$name row $i')),
            if (artist) TextButton(onPressed: () => context.push('/artist/1'), child: const Text('open artist')),
          ],
        ),
      );
}

GoRouter _router() => GoRouter(
      initialLocation: '/home',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (_, _, shell) => AppChrome(
            index: shell.currentIndex,
            onSelect: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
            child: shell,
          ),
          branches: [
            StatefulShellBranch(routes: [GoRoute(path: '/home', builder: (_, _) => const _Tab('home', avatar: true))]),
            StatefulShellBranch(routes: [GoRoute(path: '/search', builder: (_, _) => const _Tab('search'))]),
            StatefulShellBranch(routes: [GoRoute(path: '/library', builder: (_, _) => const _Tab('library', artist: true))]),
          ],
        ),
        GoRoute(path: '/profile', builder: (_, _) => const _Tab('profile')),
        ShellRoute(
          builder: (context, _, child) => AppChrome(
            index: AppChrome.lastTab,
            onSelect: (i) => context.go(VizeTabBar.tabRoutes[i]),
            child: child,
          ),
          routes: [GoRoute(path: '/artist/:id', builder: (_, _) => const _Tab('artist'))],
        ),
      ],
    );

void main() {
  testWidgets('three tabs are shown; detail screen keeps the tab bar; tab scroll is preserved', (t) async {
    t.view.physicalSize = const Size(400, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp.router(theme: VizeTheme.dark(), routerConfig: _router()));
    await t.pumpAndSettle();
    for (final label in ['Главная', 'Поиск', 'Медиатека']) {
      expect(find.text(label), findsOneWidget);
    }

    await t.tap(find.text('Медиатека'));
    await t.pumpAndSettle();
    await t.drag(find.byType(ListView), const Offset(0, -300));
    await t.pumpAndSettle();
    expect(find.text('library row 0'), findsNothing);

    await t.tap(find.text('Главная'));
    await t.pumpAndSettle();
    await t.tap(find.text('Медиатека'));
    await t.pumpAndSettle();
    expect(find.text('library row 0'), findsNothing, reason: 'scroll position kept');

    await t.dragUntilVisible(find.text('open artist'), find.byType(ListView), const Offset(0, -300));
    await t.tap(find.text('open artist'));
    await t.pumpAndSettle();
    expect(find.text('artist row 0'), findsOneWidget);
    expect(find.text('Главная'), findsOneWidget);
    expect(find.text('Профиль'), findsNothing, reason: 'no profile tab');
  });

  testWidgets('home avatar opens /profile without tab bar', (t) async {
    t.view.physicalSize = const Size(400, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp.router(theme: VizeTheme.dark(), routerConfig: _router()));
    await t.pumpAndSettle();
    await t.tap(find.byType(ProfileAvatarButton));
    await t.pumpAndSettle();
    expect(find.text('profile row 0'), findsOneWidget);
    expect(find.byType(VizeTabBar), findsNothing);
  });

  testWidgets('genre tile colour is deterministic per id', (t) async {
    const text = Color(0xFFF4FBF7);
    expect(genreTileColor('abc', text), genreTileColor('abc', text));
    expect(genreTileColor('abc', text), isNot(genreTileColor('xyz', text)));
  });
}
