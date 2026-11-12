import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:music_anti_blur/catalog/catalog_screens.dart';
import 'package:music_anti_blur/catalog/discovery_screens.dart';
import 'package:music_anti_blur/library/library_screens.dart';
import 'package:music_anti_blur/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_server.dart';

const _artistId = '11111111-1111-4111-8111-111111111111';
const _albumId = '22222222-2222-4222-8222-222222222222';
const _genreA = '33333333-3333-4333-8333-333333333333';
const _genreB = '44444444-3333-4333-8333-333333333333';
const _longTitle =
    'A very very long album title that must be cut with an ellipsis instead of overflowing the row on a narrow phone screen';

Future<GoRouter> _pump(WidgetTester t, FakeServer server, String location) async {
  t.view.physicalSize = const Size(400, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final api = server.client();
  final router = GoRouter(
    initialLocation: location,
    routes: [
      GoRoute(path: '/search', builder: (_, _) => SearchScreen(api: api)),
      GoRoute(path: '/library', builder: (_, _) => LibraryScreen(api: api)),
      GoRoute(path: '/artist/:id', builder: (_, s) => ArtistScreen(api: api, id: s.pathParameters['id']!)),
      GoRoute(path: '/album/:id', builder: (_, s) => AlbumScreen(api: api, id: s.pathParameters['id']!)),
      GoRoute(path: '/genre/:id', builder: (_, _) => const Scaffold(body: Text('genre screen'))),
      GoRoute(path: '/playlist/:id', builder: (_, _) => const Scaffold(body: Text('playlist screen'))),
    ],
  );
  await t.pumpWidget(MaterialApp.router(theme: VizeTheme.dark(), routerConfig: router));
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 150));
  }
  return router;
}

Future<void> _done(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 30));
}

Map<String, dynamic> _libraryItem(String type, String id, String title) => {
      'type': type,
      'id': id,
      'title': title,
      'kind': type == 'album' ? 'album' : 'user',
      'isOwn': true,
      'trackCount': 3,
      'coverUrls': <String>[],
    };

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('library', () {
    FakeServer server() => FakeServer({
          'GET /api/v1/me/library': (
            200,
            {
              'items': [_libraryItem('playlist', _genreA, 'My mix'), _libraryItem('album', _albumId, 'Record')],
              'nextCursor': null,
            },
          ),
        });

    testWidgets('filter chips are shown and selectable', (t) async {
      await _pump(t, server(), '/library');
      expect(find.text('Плейлисты'), findsOneWidget);
      expect(find.text('Альбомы'), findsOneWidget);
      await t.tap(find.text('Альбомы'));
      await t.pump(const Duration(milliseconds: 300));
      expect(t.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Альбомы')).selected, isTrue);
      await _done(t);
    });

    testWidgets('grid toggle switches the view and is persisted', (t) async {
      await _pump(t, server(), '/library');
      expect(find.byKey(const Key('library-grid')), findsNothing);
      await t.tap(find.byTooltip('Показать сеткой'));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('library-grid')), findsOneWidget);
      expect(find.text('My mix'), findsOneWidget);
      expect((await SharedPreferences.getInstance()).getBool('library_view_grid'), isTrue);
      await _done(t);
    });

    testWidgets('saved grid mode is restored', (t) async {
      SharedPreferences.setMockInitialValues({'library_view_grid': true});
      await _pump(t, server(), '/library');
      expect(find.byKey(const Key('library-grid')), findsOneWidget);
      await _done(t);
    });
  });

  group('search', () {
    testWidgets('genre grid renders two columns and opens a genre', (t) async {
      final server = FakeServer({
        'GET /api/v1/me/search-history': (200, <dynamic>[]),
        'GET /api/v1/genres': (
          200,
          [
            {'id': _genreA, 'name': 'Rock'},
            {'id': _genreB, 'name': 'Jazz'},
          ],
        ),
      });
      await _pump(t, server, '/search');
      expect(find.text('Жанры'), findsOneWidget);
      final a = t.getTopLeft(find.byKey(const ValueKey('genre-$_genreA')));
      final b = t.getTopLeft(find.byKey(const ValueKey('genre-$_genreB')));
      expect(a.dy, b.dy, reason: 'two columns: same row');
      expect(a.dx, isNot(b.dx));
      await t.tap(find.text('Jazz'), warnIfMissed: true);
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(find.text('genre screen'), findsOneWidget);
      await _done(t);
    });
  });

  group('artist and album pages', () {
    testWidgets('artist page shows hero name, popular rows and discography carousel', (t) async {
      final server = FakeServer({
        'GET /api/v1/artists/$_artistId': (
          200,
          {
            'id': _artistId,
            'name': 'Band',
            'coverUrl': null,
            'albums': [
              {'id': _albumId, 'title': _longTitle, 'year': 2003, 'coverObjectKey': null, 'coverUrl': null},
            ],
            'popular': [
              {
                'id': '55555555-5555-4555-8555-555555555555',
                'title': 'Hit 1',
                'trackNumber': 1,
                'durationMs': 180000,
                'artistId': _artistId,
                'artistName': 'Band',
                'albumId': _albumId,
                'albumTitle': 'Record',
                'coverUrl': null,
                'coverUrlExpiresAt': null,
              },
            ],
            'genres': <dynamic>[],
          },
        ),
      });
      await _pump(t, server, '/artist/$_artistId');
      expect(t.takeException(), isNull);
      expect(find.text('Band'), findsWidgets);
      expect(find.text('Hit 1'), findsOneWidget);
      expect(find.text('Дискография'), findsOneWidget);
      expect(find.byTooltip('Слушать'), findsOneWidget);
      await _done(t);
    });

    testWidgets('album page shows breadcrumbs, play button and 56 px track rows without overflow', (t) async {
      final server = FakeServer({
        'GET /api/v1/albums/$_albumId': (
          200,
          {
            'id': _albumId,
            'title': _longTitle,
            'year': 2003,
            'coverObjectKey': null,
            'coverUrl': null,
            'artist': {'id': _artistId, 'name': 'Band'},
            'tracks': [
              {'id': '55555555-5555-4555-8555-555555555555', 'title': 'Opening', 'trackNumber': 1, 'durationMs': 90000},
            ],
            'genres': <dynamic>[],
          },
        ),
        'GET /api/v1/me/library/albums/$_albumId': (200, {'inLibrary': false}),
      });
      await _pump(t, server, '/album/$_albumId');
      expect(t.takeException(), isNull);
      expect(find.text('Band'), findsOneWidget);
      expect(find.text('›'), findsOneWidget);
      expect(find.byTooltip('Играть альбом'), findsOneWidget);
      expect(t.getSize(find.ancestor(of: find.text('Opening'), matching: find.byType(SizedBox)).first).height, 56);
      await _done(t);
    });
  });
}
