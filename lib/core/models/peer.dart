class SwarmPeer {
  final String ip;
  final String name;
  DateTime lastSeen;

  // Preferencias de interacción (Reglas del plan)
  bool canHear;  // Si false, ignoramos sus paquetes UDP
  bool canSpeakTo; // Si false, no le enviamos nuestros paquetes UDP

  SwarmPeer({
    required this.ip,
    required this.name,
    required this.lastSeen,
    this.canHear = true,
    this.canSpeakTo = true,
  });

  // Identificador unico
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SwarmPeer && runtimeType == other.runtimeType && ip == other.ip;

  @override
  int get hashCode => ip.hashCode;
}
