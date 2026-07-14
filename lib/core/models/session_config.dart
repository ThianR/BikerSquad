// Configuracion de la sesion de BikeSquad
// Abstraccion para el String contenido en el QR (Tarea 8)
class SessionConfig {
  final String ssid;
  final String password;
  final String encryptionKey;
  final String swarmId;
  final int? audioPort;
  final int? controlPort;
  final int? discoveryPort;
  final int? presencePort;
  // IP directa del Host: elimina la necesidad de descubrimiento UDP o probe TCP
  final String? hostIp;

  SessionConfig({
    required this.ssid,
    required this.password,
    required this.encryptionKey,
    required this.swarmId,
    this.audioPort,
    this.controlPort,
    this.discoveryPort,
    this.presencePort,
    this.hostIp,
  });

  // Genera el string que se codificara en la imagen QR
  String toQrString() {
    String base = "$ssid|$password|$encryptionKey|$swarmId";
    base += "|${audioPort ?? 44444}:${controlPort ?? 44445}:${discoveryPort ?? 44446}:${presencePort ?? 44447}";
    if (hostIp != null && hostIp!.isNotEmpty) {
      base += "|$hostIp";
    }
    return base;
  }

  // Parsea el string escaneado del QR
  factory SessionConfig.fromQrString(String qrStr) {
    List<String> parts = qrStr.split('|');
    if (parts.length < 4) {
      throw FormatException('Formato de QR invalido para BikeSquad');
    }

    int? aPort, cPort, dPort, pPort;
    if (parts.length >= 5) {
      List<String> ports = parts[4].split(':');
      if (ports.length == 4) {
        aPort = int.tryParse(ports[0]);
        cPort = int.tryParse(ports[1]);
        dPort = int.tryParse(ports[2]);
        pPort = int.tryParse(ports[3]);
      }
    }

    String? hostIp;
    if (parts.length >= 6 && parts[5].isNotEmpty) {
      hostIp = parts[5];
    }

    return SessionConfig(
      ssid: parts[0],
      password: parts[1],
      encryptionKey: parts[2],
      swarmId: parts[3],
      audioPort: aPort,
      controlPort: cPort,
      discoveryPort: dPort,
      presencePort: pPort,
      hostIp: hostIp,
    );
  }
}
