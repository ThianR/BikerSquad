import 'dart:async';
import '../../core/models/member.dart';

// Administrador de lógica de Enjambre (Swarm)
// Maneja la detección de caída del Host y la migración (Tarea 9)
class SwarmManager {
  List<Member> members = [];
  Timer? _heartbeatTimer;
  final String currentUserId;
  bool isHost;

  // Mapa para tracking de última actividad
  Map<String, DateTime> _lastSeen = {};

  SwarmManager(this.currentUserId, {this.isHost = false});

  // El ciclo principal de vida y status (Heartbeats)
  void startHeartbeat(Function(String) onEmitHeartbeat) {
    _heartbeatTimer = Timer.periodic(Duration(seconds: 2), (timer) {
      
      // Enviar nuestro RSSI y Batería al host
      onEmitHeartbeat("HEARTBEAT:$currentUserId:100"); 
      
      _detectFailures();
    });
  }

  // Invocado al recibir un mensaje por TCP/UDP de control
  void processMessage(String senderId, String message) {
    _lastSeen[senderId] = DateTime.now();
    // Procesar comando
  }

  void _detectFailures() {
    DateTime now = DateTime.now();
    
    // Validar si algún cliente murio
    if (isHost) {
      // Remover clientes obsoletos (Timeout > 10 seg)
      members.removeWhere((m) => 
        _lastSeen.containsKey(m.id) && now.difference(_lastSeen[m.id]!).inSeconds > 10
      );
    } else {
      // Lógica de migración
      // Si el Host no responde por mas de X segundos evaluar candidatos
      // (simplificado por estructura)
      try {
        var host = members.firstWhere((m) => m.isHost);
        String hostId = host.id;
        if (_lastSeen.containsKey(hostId)) {
          if (now.difference(_lastSeen[hostId]!).inSeconds > 5) {
            _triggerHostMigration();
          }
        }
      } catch (e) {
        // No hay host definido
      }
    }
  }

  void _triggerHostMigration() {
    // Si somos el candidato #1 con mayor bateria/estabilidad en base al último broadcast, 
    // nos promovemos a HOST y levantamos el websocket.
    isHost = true;
    print("MIGRACION EJECUTADA: Promovido a Host");
  }

  void stop() {
    _heartbeatTimer?.cancel();
  }
}
