import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_anti_blur/account/avatar_editor.dart';
import 'package:music_anti_blur/api/api_client.dart';
import 'package:music_anti_blur/theme.dart';
import 'package:music_anti_blur/widgets/user_avatar.dart';

class _CountingApi extends ApiClient {
  _CountingApi() : super(baseUrl: 'http://fake');
  int uploads = 0;
  int deletes = 0;

  @override
  Future<UserDto> uploadAvatar(List<int> jpegBytes) async {
    uploads++;
    return UserDto(id: '1', role: 'user');
  }

  @override
  Future<UserDto> deleteAvatar() async {
    deletes++;
    return UserDto(id: '1', role: 'user');
  }
}

Widget _wrap(Widget child) => MaterialApp(theme: VizeTheme.dark(), home: Scaffold(body: Center(child: child)));

void main() {
  testWidgets('shows first letter, uppercase, white 700, on server color', (t) async {
    await t.pumpWidget(_wrap(const UserAvatar(name: 'anna', color: '#6A1B9A', size: 40)));
    final text = t.widget<Text>(find.text('A'));
    expect(text.style?.color, Colors.white);
    expect(text.style?.fontWeight, FontWeight.w700);
    final box = t.widget<Container>(find.byKey(const ValueKey('user-avatar-letter')));
    expect((box.decoration as BoxDecoration).color, const Color(0xFF6A1B9A));
    expect(find.byKey(const ValueKey('user-avatar-image')), findsNothing);
  });

  testWidgets('empty name falls back to question mark', (t) async {
    await t.pumpWidget(_wrap(const UserAvatar(name: '  ', color: '#1565C0')));
    expect(find.text('?'), findsOneWidget);
  });

  testWidgets('renders network image when avatarUrl is set', (t) async {
    await t.pumpWidget(_wrap(const UserAvatar(name: 'bob', avatarUrl: 'http://fake/a.jpg', color: '#1565C0')));
    expect(find.byKey(const ValueKey('user-avatar-image')), findsOneWidget);
  });

  test('parseAvatarColor accepts hex and rejects garbage', () {
    expect(parseAvatarColor('#C62828'), const Color(0xFFC62828));
    expect(parseAvatarColor('nope'), isNull);
    expect(parseAvatarColor(null), isNull);
  });

  testWidgets('cancelling the confirm dialog does not call the API', (t) async {
    final api = _CountingApi();
    late BuildContext ctx;
    await t.pumpWidget(_wrap(Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    })));
    final src = Uint8List.fromList([1, 2, 3]);
    // Кроппер отдаёт валидный PNG 2x2, пользователь отменяет подтверждение.
    final png = Uint8List.fromList(
      [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0x0D, 0x49, 0x48, 0x44, 0x52, 0, 0, 0, 1, 0, 0, 0, 1, 8, 2, 0, 0, 0, 0x90, 0x77, 0x53, 0xDE, 0, 0, 0, 0x0C, 0x49, 0x44, 0x41, 0x54, 0x08, 0xD7, 0x63, 0xF8, 0xFF, 0xFF, 0x3F, 0, 0x05, 0xFE, 0x02, 0xFE, 0xDC, 0xCC, 0x59, 0xE7, 0, 0, 0, 0, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82],
    );
    final result = uploadAvatarFlow(ctx, api, pick: () async => src, crop: (_, _) async => png);
    await t.pumpAndSettle();
    expect(find.text('Установить это фото?'), findsOneWidget);
    await t.tap(find.text('Отмена'));
    await t.pumpAndSettle();
    expect(await result, isFalse);
    expect(api.uploads, 0);
  });

  testWidgets('cancelling the crop step does not call the API', (t) async {
    final api = _CountingApi();
    late BuildContext ctx;
    await t.pumpWidget(_wrap(Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    })));
    final ok = await uploadAvatarFlow(ctx, api, pick: () async => Uint8List.fromList([1]), crop: (_, _) async => null);
    expect(ok, isFalse);
    expect(api.uploads, 0);
  });
}
