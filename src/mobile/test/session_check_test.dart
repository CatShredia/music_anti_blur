import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_anti_blur/api/api_client.dart';
import 'package:music_anti_blur/main.dart';

enum _Mode { live, expired, refreshOk, offline }

class _Api extends ApiClient {
  _Api(this.mode) : super(baseUrl: 'http://fake');

  final _Mode mode;
  bool tokens = true;
  var cleared = 0;
  var meCalls = 0;

  @override
  Future<bool> hasSession() async => tokens;

  @override
  Future<void> clearSession() async {
    tokens = false;
    cleared++;
  }

  @override
  Future<UserDto> me() async {
    meCalls++;
    switch (mode) {
      case _Mode.live:
        return _user();
      case _Mode.refreshOk:
        if (meCalls == 1) throw ApiException(401, 'unauthorized', 'x');
        return _user();
      case _Mode.expired:
        throw ApiException(401, 'unauthorized', 'x');
      case _Mode.offline:
        throw ApiException(0, 'connection_failed', 'x');
    }
  }

  @override
  Future<bool> refresh() async {
    if (mode == _Mode.refreshOk) return true;
    throw DioException(
      requestOptions: RequestOptions(path: '/auth/refresh'),
      response: Response(requestOptions: RequestOptions(path: '/auth/refresh'), statusCode: 401),
    );
  }

  UserDto _user() => UserDto.fromJson({'id': 'u', 'email': 'a@b.c', 'role': 'admin', 'emailVerified': true});
}

void main() {
  test('expired session: tokens cleared, notice set', () async {
    final api = _Api(_Mode.expired);
    final r = await api.verifySession();
    expect(r.status, SessionStatus.expired);
    expect(api.cleared, 1);
    expect(api.takeSessionExpiredNotice(), isTrue);
    expect(api.takeSessionExpiredNotice(), isFalse);
  });

  test('live session stays; refresh recovers an expired access token', () async {
    final live = _Api(_Mode.live);
    expect((await live.verifySession()).status, SessionStatus.valid);
    expect(live.cleared, 0);
    final refreshed = _Api(_Mode.refreshOk);
    expect((await refreshed.verifySession()).status, SessionStatus.valid);
    expect(refreshed.cleared, 0);
  });

  test('server unreachable: tokens untouched', () async {
    final api = _Api(_Mode.offline);
    expect((await api.verifySession()).status, SessionStatus.offline);
    expect(api.cleared, 0);
    expect(api.tokens, isTrue);
  });

  test('no tokens: none, no request', () async {
    final api = _Api(_Mode.live)..tokens = false;
    expect((await api.verifySession()).status, SessionStatus.none);
    expect(api.meCalls, 0);
  });

  testWidgets('expired session opens /login with a message', (t) async {
    final api = _Api(_Mode.expired);
    await t.pumpWidget(MusicAntiBlurApp(api: api));
    await t.pumpAndSettle();
    expect(find.text('Сессия истекла, войдите снова'), findsOneWidget);
    expect(api.tokens, isFalse);
  });
}
