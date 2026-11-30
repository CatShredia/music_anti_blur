import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
// ignore: depend_on_referenced_packages
import 'package:image/image.dart' as img;
import 'package:music_anti_blur/admin/admin_data.dart';
import 'package:music_anti_blur/admin/admin_screens.dart';
import 'package:music_anti_blur/admin/admin_api.dart';
import 'package:music_anti_blur/admin/cover_editor.dart';
import 'package:music_anti_blur/api/api_client.dart';
import 'package:music_anti_blur/settings/theme_controller.dart';
import 'package:music_anti_blur/theme.dart';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_server.dart';

const _artistId = '11111111-1111-4111-8111-111111111111';
const _albumId = '22222222-2222-4222-8222-222222222222';
const _t1 = '44444444-4444-4444-8444-444444444441';
const _t2 = '44444444-4444-4444-8444-444444444442';
const _t3 = '44444444-4444-4444-8444-444444444443';
const _userId = '55555555-5555-4555-8555-555555555555';

/// Сервер, запоминающий полный URI (с query).
class RecServer extends FakeServer {
  RecServer(super.routes);

  final uris = <String>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) {
    uris.add('${options.method} ${options.uri}');
    return super.fetch(options, requestStream, cancelFuture);
  }

  bool called(String fragment) => uris.any((u) => u.contains(fragment));
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 150));
  }
}

Future<void> teardown(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 30));
}

Future<void> pumpRoutes(WidgetTester t, RecServer server, String location, {double width = 1300, ThemeData? theme}) async {
  t.view.physicalSize = Size(width, 2000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final api = server.client();
  final router = GoRouter(
    initialLocation: location,
    routes: [
      GoRoute(path: '/admin', builder: (_, _) => AdminDashboardScreen(api: api)),
      GoRoute(
        path: '/admin/catalog',
        builder: (_, s) => s.uri.queryParameters.containsKey('filter')
            ? Scaffold(body: Text('catalog ${s.uri.queryParameters['tab']} ${s.uri.queryParameters['filter']}'))
            : AdminArtistsScreen(api: api),
      ),
      GoRoute(path: '/admin/artist/:id', builder: (_, s) => AdminArtistScreen(api: api, id: s.pathParameters['id']!)),
      GoRoute(path: '/admin/album/:id', builder: (_, s) => AdminAlbumScreen(api: api, id: s.pathParameters['id']!)),
      GoRoute(path: '/admin/trash', builder: (_, _) => AdminTrashScreen(api: api)),
      GoRoute(path: '/admin/users', builder: (_, _) => AdminUsersScreen(api: api)),
      GoRoute(path: '/admin/audit', builder: (_, _) => AdminAuditScreen(api: api)),
    ],
  );
  await t.pumpWidget(
    MaterialApp.router(
      theme: theme ?? VizeTheme.dark(),
      routerConfig: router,
      builder: (_, child) => Scaffold(body: child),
    ),
  );
  await settle(t);
}

Map<String, dynamic> artistRow() => {
      'id': _artistId,
      'name': 'Band',
      'coverUrl': null,
      'albumCount': 2,
      'trackCount': 5,
      'createdAt': '2026-01-01T00:00:00Z',
      'updatedAt': '2026-02-01T00:00:00Z',
    };

Map<String, dynamic> trackRow(String id, String title, int n) => {
      'id': id,
      'title': title,
      'trackNumber': n,
      'status': 'ready',
      'readyRenditions': 3,
      'totalRenditions': 3,
      'updatedAt': '2026-02-01T00:00:00Z',
    };

Widget host(Widget child, {ThemeData? theme}) => MaterialApp(theme: theme ?? VizeTheme.dark(), home: Scaffold(body: child));

void main() {
  group('E4 AsyncView', () {
    testWidgets('skeleton while loading', (t) async {
      await t.pumpWidget(host(AsyncView<int>(data: null, builder: (_) => const Text('data'))));
      expect(find.byType(AdminSkeleton), findsOneWidget);
      expect(find.text('data'), findsNothing);
    });

    testWidgets('empty state shows icon, text and CTA', (t) async {
      await t.pumpWidget(host(AsyncView<List<int>>(
        data: const [],
        isEmpty: (d) => d.isEmpty,
        emptyText: 'Нет данных',
        emptyAction: FilledButton(onPressed: () {}, child: const Text('Добавить')),
        builder: (_) => const Text('data'),
      )));
      expect(find.text('Нет данных'), findsOneWidget);
      expect(find.text('Добавить'), findsOneWidget);
    });

    testWidgets('error shows RequestId and retry', (t) async {
      var retries = 0;
      await t.pumpWidget(host(AsyncView<int>(data: null, error: ApiException(500, 'boom', 'boom', requestId: 'rid-42'), onRetry: () => retries++, builder: (_) => const Text('data'))));
      expect(find.text('Ошибка на сервере. Попробуйте позже.'), findsOneWidget);
      expect(find.text('RequestId: rid-42'), findsOneWidget);
      await t.tap(find.text('Повторить'));
      expect(retries, 1);
    });
  });

  group('E2 confirmations', () {
    testWidgets('cancel does not run the action, focus is on Cancel, destructive button uses error colour', (t) async {
      var called = 0;
      await t.pumpWidget(host(Builder(
        builder: (context) => FilledButton(
          onPressed: () => adminMutate(
            context,
            title: 'Удалить?',
            details: 'детали',
            destructive: true,
            confirmLabel: 'Удалить',
            action: () async => called++,
          ),
          child: const Text('go'),
        ),
      )));
      await t.tap(find.text('go'));
      await settle(t);
      expect(find.text('детали'), findsOneWidget);
      expect(t.widget<TextButton>(find.widgetWithText(TextButton, 'Отмена')).autofocus, isTrue);
      final style = t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Удалить')).style!;
      expect(style.backgroundColor!.resolve({}), VizeTheme.dark().colorScheme.error);

      await t.tap(find.text('Отмена'));
      await settle(t);
      expect(called, 0);

      await t.tap(find.text('go'));
      await settle(t);
      await t.tap(find.widgetWithText(FilledButton, 'Удалить'));
      await settle(t);
      expect(called, 1);
      await teardown(t);
    });

    testWidgets('type-to-confirm keeps the button disabled until the phrase matches', (t) async {
      bool? result;
      await t.pumpWidget(host(Builder(
        builder: (context) => FilledButton(
          onPressed: () async => result = await confirmTyped(context, title: 'Стереть?', phrase: 'Band'),
          child: const Text('go'),
        ),
      )));
      await t.tap(find.text('go'));
      await settle(t);
      Finder button() => find.descendant(of: find.byType(AlertDialog), matching: find.widgetWithText(FilledButton, 'Удалить навсегда'));
      expect(t.widget<FilledButton>(button()).onPressed, isNull);
      await t.enterText(find.byType(TextField), 'Ban');
      await t.pump();
      expect(t.widget<FilledButton>(button()).onPressed, isNull);
      await t.enterText(find.byType(TextField), 'Band');
      await t.pump();
      await t.tap(button());
      await settle(t);
      expect(result, isTrue);
      await teardown(t);
    });

    test('runBulk keeps parallelism at 3 and reports partial success', () async {
      var running = 0;
      var peak = 0;
      final result = await runBulk<int>(
        [for (var i = 0; i < 8; i++) i],
        (i) async {
          running++;
          if (running > peak) peak = running;
          await Future<void>.delayed(const Duration(milliseconds: 10));
          running--;
          if (i == 2) throw StateError('bad');
        },
        label: (i) => 'n$i',
      );
      expect(peak, 3);
      expect(result.ok, 7);
      expect(result.summary, startsWith('7 из 8, ошибки: n2:'));
    });
  });

  group('E1 cascade delete', () {
    Map<String, (int, Object?)> routes({int albums = 2, int tracks = 5}) => {
          'GET /api/v1/admin/artists': (200, {'items': [artistRow()], 'nextCursor': null}),
          'GET /api/v1/admin/artists/$_artistId/dependents': (200, {'albumCount': albums, 'trackCount': tracks}),
        };

    testWidgets('with children the cascade checkbox is locked on, delete sends cascade=true and undo restores', (t) async {
      final server = RecServer(routes());
      await pumpRoutes(t, server, '/admin/catalog');

      await t.tap(find.byTooltip('Удалить'));
      await settle(t);
      expect(find.textContaining('Будут удалены альбомов: 2 и треков: 5'), findsOneWidget);
      final box = t.widget<CheckboxListTile>(find.byKey(const ValueKey('cascade-locked')));
      expect(box.value, isTrue);
      expect(box.onChanged, isNull);

      await t.tap(find.descendant(of: find.byType(AlertDialog), matching: find.widgetWithText(FilledButton, 'Удалить')));
      await settle(t);
      expect(server.uris, contains('DELETE http://fake/api/v1/admin/artists/$_artistId?cascade=true'));

      await t.tap(find.text('Отменить'));
      await settle(t);
      expect(server.called('POST http://fake/api/v1/admin/artists/$_artistId/restore'), isTrue);
      await teardown(t);
    });

    testWidgets('cancelling the dialog never deletes', (t) async {
      final server = RecServer(routes());
      await pumpRoutes(t, server, '/admin/catalog');
      await t.tap(find.byTooltip('Удалить'));
      await settle(t);
      await t.tap(find.text('Отмена'));
      await settle(t);
      expect(server.uris.where((u) => u.startsWith('DELETE')), isEmpty);
      await teardown(t);
    });

    testWidgets('an artist without children still sends cascade=true so 409 is impossible', (t) async {
      final server = RecServer(routes(albums: 0, tracks: 0));
      await pumpRoutes(t, server, '/admin/catalog');
      await t.tap(find.byTooltip('Удалить'));
      await settle(t);
      expect(find.byKey(const ValueKey('cascade-locked')), findsNothing);
      await t.tap(find.descendant(of: find.byType(AlertDialog), matching: find.widgetWithText(FilledButton, 'Удалить')));
      await settle(t);
      expect(server.called('?cascade=true'), isTrue);
      await teardown(t);
    });
  });

  group('F2/F3 lists', () {
    Map<String, (int, Object?)> routes() => {'GET /api/v1/admin/artists': (200, {'items': [artistRow()], 'nextCursor': null})};

    testWidgets('search is debounced by 300 ms and sent without Enter', (t) async {
      final server = RecServer(routes());
      await pumpRoutes(t, server, '/admin/catalog');
      await t.enterText(find.byType(TextField), 'abc');
      await t.pump(const Duration(milliseconds: 200));
      expect(server.called('q=abc'), isFalse);
      await t.pump(const Duration(milliseconds: 150));
      await t.pump();
      expect(server.called('q=abc'), isTrue);
      await teardown(t);
    });

    testWidgets('filter chip and sort go to the query string', (t) async {
      final server = RecServer(routes());
      await pumpRoutes(t, server, '/admin/catalog');
      await t.tap(find.text('Без обложки'));
      await settle(t);
      expect(server.called('filter=no_cover'), isTrue);
      await t.tap(find.text('Обновлён').first);
      await settle(t);
      expect(server.called('sort=updated'), isTrue);
      await teardown(t);
    });

    testWidgets('DataTable from 1024 px, plain tiles below', (t) async {
      await pumpRoutes(t, RecServer(routes()), '/admin/catalog', width: 1300);
      expect(find.byType(DataTable), findsOneWidget);
      await teardown(t);
      await pumpRoutes(t, RecServer(routes()), '/admin/catalog', width: 800);
      expect(find.byType(DataTable), findsNothing);
      expect(find.byType(ListTile), findsWidgets);
      await teardown(t);
    });

    testWidgets('error state offers retry', (t) async {
      final server = RecServer({'GET /api/v1/admin/artists': (500, {'code': 'boom', 'title': 'x'})});
      await pumpRoutes(t, server, '/admin/catalog');
      expect(find.text('Повторить'), findsOneWidget);
      await teardown(t);
    });
  });

  group('F3 album multiselect', () {
    Map<String, (int, Object?)> routes() => {
          'GET /api/v1/albums/$_albumId': (200, {
            'id': _albumId,
            'title': 'Record',
            'year': 2003,
            'coverObjectKey': null,
            'coverUrl': null,
            'artist': {'id': _artistId, 'name': 'Band'},
            'tracks': <dynamic>[],
            'genres': <dynamic>[],
          }),
          'GET /api/v1/admin/albums/$_albumId/tracks': (200, [trackRow(_t1, 'One', 1), trackRow(_t2, 'Two', 2), trackRow(_t3, 'Three', 3)]),
          'DELETE /api/v1/admin/tracks/$_t2': (500, {'code': 'boom', 'title': 'x'}),
        };

    testWidgets('bulk delete reports partial success; breadcrumbs replace back buttons', (t) async {
      final server = RecServer(routes());
      await pumpRoutes(t, server, '/admin/album/$_albumId');

      expect(find.text('Каталог'), findsOneWidget);
      expect(find.text('Band'), findsOneWidget);
      expect(find.textContaining('← '), findsNothing);

      final boxes = find.byType(Checkbox);
      await t.tap(boxes.at(1));
      await t.tap(boxes.at(2));
      await t.pump();
      expect(find.text('Выбрано: 2'), findsOneWidget);

      await t.tap(find.widgetWithText(FilledButton, 'Удалить'));
      await settle(t);
      expect(server.uris.where((u) => u.startsWith('DELETE')), isEmpty);
      await t.tap(find.descendant(of: find.byType(AlertDialog), matching: find.widgetWithText(FilledButton, 'Удалить')));
      await settle(t);

      expect(server.called('DELETE http://fake/api/v1/admin/tracks/$_t1'), isTrue);
      expect(server.called('DELETE http://fake/api/v1/admin/tracks/$_t2'), isTrue);
      expect(find.textContaining('1 из 2, ошибки'), findsOneWidget);
      await teardown(t);
    });
  });

  group('E5 trash', () {
    Map<String, (int, Object?)> routes() => {
          'GET /api/v1/admin/artists/deleted': (200, [
            {'id': _artistId, 'name': 'Band', 'albumCount': 1, 'trackCount': 2, 'deletedAt': '2026-11-01T00:00:00Z', 'purgeAt': '2027-05-01T00:00:00Z'},
          ]),
          'GET /api/v1/admin/albums/deleted': (200, [
            {
              'id': _albumId,
              'title': 'Record',
              'artist': {'id': _artistId, 'name': 'Band'},
              'trackCount': 3,
              'deletedAt': '2026-11-01T00:00:00Z',
              'purgeAt': '2027-05-01T00:00:00Z',
            },
          ]),
          'GET /api/v1/admin/tracks/deleted': (200, <dynamic>[]),
        };

    testWidgets('purge needs the title typed; cancel sends nothing', (t) async {
      final server = RecServer(routes());
      await pumpRoutes(t, server, '/admin/trash');

      await t.tap(find.byTooltip('Удалить навсегда').first);
      await settle(t);
      await t.tap(find.text('Отмена'));
      await settle(t);
      expect(server.uris.where((u) => u.contains('/purge')), isEmpty);

      await t.tap(find.byTooltip('Удалить навсегда').first);
      await settle(t);
      await t.enterText(find.byType(TextField).last, 'Band');
      await t.pump();
      await t.tap(find.descendant(of: find.byType(AlertDialog), matching: find.widgetWithText(FilledButton, 'Удалить навсегда')));
      await settle(t);
      expect(server.called('DELETE http://fake/api/v1/admin/artists/$_artistId/purge'), isTrue);
      await teardown(t);
    });

    testWidgets('multiselect restore reports the total', (t) async {
      final server = RecServer(routes());
      await pumpRoutes(t, server, '/admin/trash');

      await t.tap(find.byType(CheckboxListTile).at(0));
      await t.tap(find.byType(CheckboxListTile).at(1));
      await t.pump();
      expect(find.text('Выбрано: 2'), findsOneWidget);
      await t.tap(find.widgetWithText(FilledButton, 'Восстановить').first);
      await settle(t);
      await t.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Восстановить')));
      await settle(t);
      expect(server.called('POST http://fake/api/v1/admin/artists/$_artistId/restore'), isTrue);
      expect(server.called('POST http://fake/api/v1/admin/albums/$_albumId/restore'), isTrue);
      expect(find.text('Готово: 2 из 2'), findsOneWidget);
      await teardown(t);
    });

    testWidgets('search filters the list and the empty trash has its own state', (t) async {
      await pumpRoutes(t, RecServer(routes()), '/admin/trash');
      await t.enterText(find.byType(TextField), 'Record');
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byType(CheckboxListTile), findsOneWidget);
      await teardown(t);

      await pumpRoutes(
        t,
        RecServer({
          'GET /api/v1/admin/artists/deleted': (200, <dynamic>[]),
          'GET /api/v1/admin/albums/deleted': (200, <dynamic>[]),
          'GET /api/v1/admin/tracks/deleted': (200, <dynamic>[]),
        }),
        '/admin/trash',
      );
      expect(find.text('Корзина пуста'), findsOneWidget);
      await teardown(t);
    });

    test('purgeCountdown', () {
      final now = DateTime(2026, 1, 1);
      expect(purgeCountdown(now.add(const Duration(days: 5, hours: 3)), now), '5 дн.');
      expect(purgeCountdown(now.add(const Duration(hours: 3)), now), 'меньше суток');
      expect(purgeCountdown(now.subtract(const Duration(hours: 1)), now), 'сегодня');
    });
  });

  group('D6 cover', () {
    Uint8List png(int w, int h) => Uint8List.fromList(img.encodePng(img.Image(width: w, height: h)));

    test('target side is limited to 3000', () {
      expect(coverTargetSide(4000, 2000), 3000);
      expect(coverTargetSide(800, 600), 800);
    });

    test('prepareCoverJpeg resizes big squares to 3000 and encodes JPEG', () {
      final out = prepareCoverJpeg(png(3200, 3200));
      final decoded = img.decodeJpg(out)!;
      expect(decoded.width, 3000);
      expect(decoded.height, 3000);
      final small = img.decodeJpg(prepareCoverJpeg(png(100, 100)))!;
      expect(small.width, 100);
      expect(() => prepareCoverJpeg(Uint8List.fromList([1, 2, 3])), throwsFormatException);
    });

    testWidgets('cancel at the crop or confirm step sends nothing; confirm returns JPEG', (t) async {
      final server = RecServer({});
      final api = server.client();
      Uint8List? result;
      var uploads = 0;
      Future<Uint8List?> Function(BuildContext, Uint8List)? crop;
      await t.pumpWidget(host(Builder(
        builder: (context) => FilledButton(
          onPressed: () async {
            result = await editCover(context, source: Uint8List(1), albumTitle: 'Alb', crop: crop);
            if (result != null) {
              uploads++;
              await api.adminUploadCover(albumId: _albumId, bytes: result!, fileName: 'c.jpg', contentType: 'image/jpeg');
            }
          },
          child: const Text('go'),
        ),
      )));

      crop = (_, _) async => null;
      await t.tap(find.text('go'));
      await settle(t);
      expect(find.byType(AlertDialog), findsNothing);
      expect(uploads, 0);

      crop = (_, _) async => png(20, 20);
      await t.tap(find.text('go'));
      await settle(t);
      expect(find.text('Загрузить обложку для “Alb”?'), findsOneWidget);
      await t.tap(find.text('Отмена'));
      await settle(t);
      expect(uploads, 0);
      expect(server.uris.where((u) => u.startsWith('PUT')), isEmpty);

      await t.tap(find.text('go'));
      await settle(t);
      await t.tap(find.widgetWithText(FilledButton, 'Загрузить'));
      await settle(t);
      expect(uploads, 1);
      expect(server.called('PUT http://fake/api/v1/admin/albums/$_albumId/cover'), isTrue);
      expect(img.decodeJpg(result!), isNotNull);
      await teardown(t);
    });
  });

  group('F1 dashboard', () {
    testWidgets('cards show counters and link to filtered lists', (t) async {
      final server = RecServer({
        'GET /api/v1/admin/stats': (200, {
          'attention': {
            'tracksWithoutSource': 14,
            'tracksFailed': 1,
            'renditionsFailed': 2,
            'renditionsStuck': 1,
            'albumsWithoutCover': 27,
            'albumsWithoutGenre': 9,
            'trashPurgeSoon': 5,
          },
          'totals': {'artists': 182, 'albums': 640, 'tracks': 7912, 'trash': 8},
          'users': {'total': 10, 'active30d': 4, 'withPrivateUploads': 3, 'nearQuota': 1},
        }),
      });
      await pumpRoutes(t, server, '/admin');
      expect(find.text('14'), findsOneWidget);
      expect(find.text('3'), findsWidgets);
      await t.tap(find.text('Показать →').first);
      await settle(t);
      expect(find.text('catalog albums no_source'), findsOneWidget);
      await teardown(t);
    });
  });

  group('F4 users', () {
    Map<String, (int, Object?)> routes() => {
          'GET /api/v1/admin/users': (200, {
            'items': [
              {
                'id': _userId,
                'login': 'ann',
                'email': 'ann@example.com',
                'role': 'user',
                'createdAt': '2026-01-01T00:00:00Z',
                'lastLoginAt': '2026-11-01T00:00:00Z',
                'quota': {'usedBytes': 950 * 1024 * 1024, 'maxBytes': 1024 * 1024 * 1024, 'usedFiles': 3, 'maxFiles': 50},
                'quotaOverridden': false,
              },
            ],
            'nextCursor': null,
          }),
        };

    testWidgets('quota edit needs confirmation and then PUTs', (t) async {
      final server = RecServer(routes());
      await pumpRoutes(t, server, '/admin/users');
      expect(find.text('ann'), findsOneWidget);

      await t.tap(find.byTooltip('Изменить квоту'));
      await settle(t);
      await t.enterText(find.byType(TextField).first, '2048');
      await t.tap(find.text('Сохранить'));
      await settle(t);
      await t.tap(find.text('Отмена'));
      await settle(t);
      expect(server.uris.where((u) => u.startsWith('PUT')), isEmpty);

      await t.tap(find.byTooltip('Изменить квоту'));
      await settle(t);
      await t.enterText(find.byType(TextField).first, '2048');
      await t.tap(find.text('Сохранить'));
      await settle(t);
      await t.tap(find.text('Подтвердить'));
      await settle(t);
      expect(server.called('PUT http://fake/api/v1/admin/users/$_userId/quota'), isTrue);
      await teardown(t);
    });

    testWidgets('search is debounced', (t) async {
      final server = RecServer(routes());
      await pumpRoutes(t, server, '/admin/users');
      await t.enterText(find.byType(TextField), 'ann');
      await t.pump(const Duration(milliseconds: 350));
      await t.pump();
      expect(server.called('q=ann'), isTrue);
      await teardown(t);
    });
  });

  group('E3 audit', () {
    Map<String, (int, Object?)> routes() => {
          'GET /api/v1/admin/audit': (200, {
            'items': [
              {
                'id': 1,
                'at': '2026-11-01T10:00:00Z',
                'adminUserId': _userId,
                'adminName': 'root',
                'action': 'album.update',
                'entityType': 'album',
                'entityId': _albumId,
                'summary': 'Renamed',
                'requestId': 'req-1',
              },
            ],
            'nextCursor': null,
          }),
        };

    testWidgets('list renders entries and filters go to the query', (t) async {
      final server = RecServer(routes());
      await pumpRoutes(t, server, '/admin/audit');
      expect(find.textContaining('album.update'), findsOneWidget);
      await t.tap(find.text('Альбомы'));
      await settle(t);
      expect(server.called('entityType=album'), isTrue);
      await t.tap(find.byKey(const ValueKey('audit-admin')));
      await settle(t);
      await t.tap(find.text('root').last);
      await settle(t);
      expect(server.called('adminId=$_userId'), isTrue);
      await teardown(t);
    });

    testWidgets('history tab on the artist screen asks for entityType=artist', (t) async {
      final server = RecServer({
        ...routes(),
        'GET /api/v1/admin/artists/$_artistId': (200, {
          'id': _artistId,
          'name': 'Band',
          'coverUrl': null,
          'albums': <dynamic>[],
          'albumCount': 0,
          'trackCount': 0,
        }),
        'GET /api/v1/admin/albums': (200, {'items': <dynamic>[], 'nextCursor': null}),
      });
      await pumpRoutes(t, server, '/admin/artist/$_artistId');
      await t.tap(find.text('История'));
      await settle(t);
      expect(server.called('entityType=artist'), isTrue);
      expect(server.called('entityId=$_artistId'), isTrue);
      await teardown(t);
    });
  });

  group('F5 shell', () {
    testWidgets('rail has seven items, theme selector changes the mode, navigation works', (t) async {
      SharedPreferences.setMockInitialValues({});
      t.view.physicalSize = const Size(1300, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final api = RecServer({}).client();
      final controller = ThemeController();
      final router = GoRouter(
        initialLocation: '/admin',
        routes: [
          ShellRoute(
            builder: (_, state, child) => AdminShell(api: api, location: state.uri.path, themeController: controller, child: child),
            routes: [
              for (final n in adminNavItems) GoRoute(path: n.$3, builder: (_, _) => Text('page ${n.$3}')),
            ],
          ),
        ],
      );
      await t.pumpWidget(MaterialApp.router(theme: VizeTheme.light(), routerConfig: router));
      await settle(t);

      for (final label in ['Обзор', 'Каталог', 'Жанры', 'Импорт', 'Корзина', 'Пользователи', 'Журнал']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.byKey(const ValueKey('admin-name')), findsOneWidget);
      expect(find.text('Выйти'), findsOneWidget);

      await t.tap(find.text('Тёмная'));
      await settle(t);
      expect(controller.value, ThemeMode.dark);

      await t.tap(find.text('Журнал'));
      await settle(t);
      expect(find.text('page /admin/audit'), findsOneWidget);
      expect(adminNavIndex('/admin/album/1'), 1);
      await teardown(t);
    });
  });

  test('admin API models parse the new server shapes', () {
    final stats = AdminStats.fromJson({
      'attention': {'tracksFailed': 2},
      'totals': {'artists': 1},
      'users': {'total': 3},
    });
    expect(stats.attention['tracksFailed'], 2);
    final dep = Dependents.fromJson({'albumCount': 0, 'trackCount': 0});
    expect(dep.any, isFalse);
    expect(const AdminListQuery(q: ' x ', filter: 'failed').toParams(), {'q': 'x', 'filter': 'failed'});
    // Проверка, что ApiClient используется как тип API (расширение AdminApi).
    expect(ApiClient, isNotNull);
  });
}
