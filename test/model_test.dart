import 'package:flutter_test/flutter_test.dart';
import 'package:bikersquad/core/models/member.dart';
import 'package:bikersquad/core/models/session_config.dart';

void main() {
  group('Model Tests (Tarea 2 y 8)', () {
    test('Member toMap and fromMap should be consistent', () {
      final member = Member(
        id: 'uuid-123',
        name: 'Carlos',
        isHost: true,
        stabilityScore: 95,
      );

      final map = member.toMap();
      final fromMap = Member.fromMap(map);

      expect(fromMap.id, member.id);
      expect(fromMap.name, member.name);
      expect(fromMap.isHost, true);
      expect(fromMap.stabilityScore, 95);
    });

    test('SessionConfig QR parsing should handle strings correctly', () {
      final config = SessionConfig(
        ssid: 'BikeNetwork',
        password: 'Pass',
        encryptionKey: 'key123',
        swarmId: 'swarm_alpha'
      );

      final qrString = config.toQrString();
      expect(qrString, "BikeNetwork|Pass|key123|swarm_alpha");

      final parsed = SessionConfig.fromQrString(qrString);
      expect(parsed.ssid, config.ssid);
      expect(parsed.swarmId, config.swarmId);
    });

    test('SessionConfig should throw error on invalid QR format', () {
      const invalidQr = "invalid|format";
      expect(() => SessionConfig.fromQrString(invalidQr), throwsFormatException);
    });
  });
}
