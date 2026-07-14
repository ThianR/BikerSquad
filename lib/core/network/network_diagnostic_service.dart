import 'dart:io';
import 'package:wifi_iot/wifi_iot.dart';

enum DiagnosticStatus { passed, failed, warning, pending }

class DiagnosticResult {
  final String title;
  final String message;
  final DiagnosticStatus status;

  DiagnosticResult(this.title, this.message, this.status);
}

class NetworkDiagnosticService {
  Future<DiagnosticResult> testWifiEnabled() async {
    try {
      bool isEnabled = await WiFiForIoTPlugin.isEnabled();
      if (isEnabled) {
        return DiagnosticResult("WiFi Activo", "El adaptador WiFi está encendido.", DiagnosticStatus.passed);
      } else {
        return DiagnosticResult("WiFi Apagado", "Debes encender el WiFi para usar BikeSquad.", DiagnosticStatus.failed);
      }
    } catch (e) {
      return DiagnosticResult("Error de WiFi", "No se pudo verificar el estado del WiFi: $e", DiagnosticStatus.warning);
    }
  }

  Future<DiagnosticResult> testNetworkInterface() async {
    try {
      final interfaces = await NetworkInterface.list();
      for (var interface in interfaces) {
        for (var addr in interface.addresses) {
          if (addr.type == InternetAddressType.IPv4 && !addr.isLoopback) {
            return DiagnosticResult("Interfaz Activa", "Detectada interfaz de red local (${addr.address}).", DiagnosticStatus.passed);
          }
        }
      }
      return DiagnosticResult("Sin Red", "No estás conectado a un Hotspot ni a un router local.", DiagnosticStatus.failed);
    } catch (e) {
      return DiagnosticResult("Error de Interfaz", "Fallo al leer interfaces de red: $e", DiagnosticStatus.failed);
    }
  }

  Future<DiagnosticResult> testUdpSocket() async {
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      return DiagnosticResult("Socket UDP", "El sistema permite abrir puertos P2P UDP.", DiagnosticStatus.passed);
    } catch (e) {
      return DiagnosticResult("Socket Bloqueado", "El sistema operativo o red bloquea el tráfico UDP P2P.", DiagnosticStatus.failed);
    } finally {
      socket?.close();
    }
  }

  Future<DiagnosticResult> testBroadcast() async {
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      socket.send("PING".codeUnits, InternetAddress("255.255.255.255"), 44446);
      return DiagnosticResult("Broadcast UDP", "El dispositivo soporta el envío de broadcast local.", DiagnosticStatus.passed);
    } catch (e) {
      return DiagnosticResult("Broadcast Limitado", "No se puede usar broadcast. El enjambre dependerá de ping TCP directo.", DiagnosticStatus.warning);
    } finally {
      socket?.close();
    }
  }

  Future<List<DiagnosticResult>> runFullDiagnostic() async {
    List<DiagnosticResult> results = [];
    results.add(await testWifiEnabled());
    results.add(await testNetworkInterface());
    results.add(await testUdpSocket());
    results.add(await testBroadcast());
    return results;
  }
}
