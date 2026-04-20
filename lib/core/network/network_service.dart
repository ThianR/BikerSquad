import 'dart:async';
import 'dart:io';

// Servicio de Red: Gestion de Sockets UDP (Audio) y TCP (Control/Handshake)
// Cumple con la Tarea 5 del desglose
class NetworkService {
  final int audioPort = 44444;
  final int controlPort = 44445;

  RawDatagramSocket _audioSocket;
  ServerSocket _controlServer;
  Socket _controlClient;

  // Streams para exponer paquetes a la capa de comunicacion superior
  final StreamController<List<int>> _audioStreamController = StreamController<List<int>>.broadcast();
  Stream<List<int>> get audioStream => _audioStreamController.stream;

  final StreamController<String> _controlStreamController = StreamController<String>.broadcast();
  Stream<String> get controlStream => _controlStreamController.stream;

  // Iniciar la red con rol de Host (Líder del enjambre)
  Future<void> startAsHost() async {
    // TCP: Escuchar conexiones de entrada (Handshake)
    _controlServer = await ServerSocket.bind(InternetAddress.anyIPv4, controlPort);
    _controlServer.listen((Socket clientSocket) {
      clientSocket.listen((List<int> data) {
        String message = String.fromCharCodes(data);
        _controlStreamController.add("HOST_RECV: $message");
        // Respuesta automatica, se puede delegar a Logica de Negocio
        clientSocket.write("ACCEPT");
      });
    });

    // UDP: Escuchar paquetes de Audio
    _audioSocket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, audioPort);
    _audioSocket.listen((RawSocketEvent event) {
      if (event == RawSocketEvent.read) {
        Datagram datagram = _audioSocket.receive();
        if (datagram != null) {
          _audioStreamController.add(datagram.data);
        }
      }
    });
  }

  // Unirse a un enjambre como Cliente
  Future<void> joinAsClient(String hostIp) async {
    // TCP: Conectar al Host
    _controlClient = await Socket.connect(hostIp, controlPort);
    _controlClient.write("JOIN_SWARM");
    _controlClient.listen((List<int> data) {
      String message = String.fromCharCodes(data);
      _controlStreamController.add("CLIENT_RECV: $message");
    });

    // UDP: Inicializar socket de audio (el cliente tambien escucha a otros y al host)
    _audioSocket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, audioPort);
    _audioSocket.listen((RawSocketEvent event) {
      if (event == RawSocketEvent.read) {
        Datagram datagram = _audioSocket.receive();
        if (datagram != null) {
          _audioStreamController.add(datagram.data);
        }
      }
    });
  }

  // Envia el paquete criptografico al Host UDP
  void sendAudioPacket(List<int> encryptedPayload, String targetIp) {
    if (_audioSocket != null) {
      _audioSocket.send(encryptedPayload, InternetAddress(targetIp), audioPort);
    }
  }

  // Limpiar recursos
  void dispose() {
    if (_audioSocket != null) _audioSocket.close();
    if (_controlServer != null) _controlServer.close();
    if (_controlClient != null) _controlClient.close();
    _audioStreamController.close();
    _controlStreamController.close();
  }
}
