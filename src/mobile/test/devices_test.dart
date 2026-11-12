import 'package:flutter_test/flutter_test.dart';
import 'package:music_anti_blur/account/devices_screen.dart';
import 'package:music_anti_blur/api/api_client.dart';
import 'package:music_anti_blur/api/client_user_agent.dart';

void main() {
  test('device session parses name, sign-in time and ip', () {
    final d = DeviceSession.fromJson({
      'deviceId': '0f8c2a6e-1111-2222-3333-444455556666',
      'lastSeenAt': '2026-11-13T10:00:00Z',
      'current': true,
      'name': 'HONOR X9b · Android 14',
      'signedInAt': '2026-11-12T09:00:00Z',
      'ip': '192.168.1.5',
    });
    expect(deviceTitle(d), 'HONOR X9b · Android 14');
    expect(d.signedInAt, DateTime.utc(2026, 11, 12, 9));
    expect(d.ip, '192.168.1.5');
  });

  test('old response without name falls back to short id', () {
    final d = DeviceSession.fromJson({
      'deviceId': '0f8c2a6e-1111-2222-3333-444455556666',
      'lastSeenAt': '2026-11-13T10:00:00Z',
    });
    expect(deviceTitle(d), 'Устройство 0f8c2a6e');
    expect(d.signedInAt, isNull);
  });

  test('user agent is built without characters that break server parsing', () {
    expect(userAgentFrom(['Android 14', 'HONOR X9b']), 'MusicAntiBlur/1.0 (Android 14; HONOR X9b)');
    expect(userAgentFrom(['Win (11); Pro', '']), 'MusicAntiBlur/1.0 (Win  11   Pro)');
    expect(userAgentFrom([]), 'MusicAntiBlur/1.0');
  });
}
