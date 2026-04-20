import 'package:flutter/foundation.dart';

// Configuración de la sesión de BikeSquad
// Abstracción para el String contenido en el QR (Tarea 8)
class SessionConfig {
  final String ssid;
  final String password;
  final String encryptionKey;
  final String swarmId;

  SessionConfig({
    @required this.ssid,
    @required this.password,
    @required this.encryptionKey,
    @required this.swarmId,
  });

  // Genera el string que se codificará en la imagen QR
  String toQrString() {
    return "$ssid|$password|$encryptionKey|$swarmId";
  }

  // Parsea el string escaneado del QR
  factory SessionConfig.fromQrString(String qrStr) {
    List<String> parts = qrStr.split('|');
    if (parts.length != 4) {
      throw FormatException('Formato de QR inválido para BikeSquad');
    }
    return SessionConfig(
      ssid: parts[0],
      password: parts[1],
      encryptionKey: parts[2],
      swarmId: parts[3],
    );
  }
}
