import 'dart:async';
import 'dart:io';
import '../models/peer.dart';

// Servicio de Red: Gestion de Sockets UDP (Audio) y TCP (Control/Handshake)
// Añadido: Control de pares (Peers) por Broadcast UDP y Unicast de audio.
class NetworkService {
  final int audioPort = 44444;
  final int controlPort = 44445;
  final int discoveryPort = 44446;
  final int presencePort = 44447; // Nuevo puerto para P2P Presence

  RawDatagramSocket? _audioSocket;
  RawDatagramSocket? _discoverySocket;
  RawDatagramSocket? _presenceSocket;
  ServerSocket? _controlServer;
  Socket? _controlClient;
  Timer? _discoveryTimer;
  Timer? _presenceTimer;

  String? _localUserName;

  // Mapa interno de Peers
  final Map<String, SwarmPeer> _peers = {};

  // Streams para exponer paquetes a la capa superior
  final StreamController<List<int>> _audioStreamController = StreamController<List<int>>.broadcast();
  Stream<List<int>> get audioStream => _audioStreamController.stream;

  final StreamController<String> _controlStreamController = StreamController<String>.broadcast();
  Stream<String> get controlStream => _controlStreamController.stream;

  // Stream para exponer la lista de pares conectados
  final StreamController<List<SwarmPeer>> _peersStreamController = StreamController<List<SwarmPeer>>.broadcast();
  Stream<List<SwarmPeer>> get peersStream => _peersStreamController.stream;

  // Activar presencia P2P (Se llama al unirse exitosamente)
  Future<void> startPresence(String userName) async {
    _localUserName = userName;
    
    // Escuchar presencias en la red
    _presenceSocket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, presencePort);
    _presenceSocket?.broadcastEnabled = true;
    _presenceSocket?.listen((RawSocketEvent event) {
      if (event == RawSocketEvent.read) {
        Datagram? d = _presenceSocket?.receive();
        if (d != null) {
          String msg = String.fromCharCodes(d.data);
          if (msg.startsWith("PEER_PRESENCE:")) {
            String peerName = msg.split(":")[1];
            String peerIp = d.address.address;
            _handlePeerPresence(peerIp, peerName);
          }
        }
      }
    });

    // Emitir presencia constante (Heartbeat)
    _presenceTimer = Timer.periodic(const Duration(seconds: 2), (timer) {
      if (_localUserName != null) {
        String msg = "PEER_PRESENCE:$_localUserName";
        _presenceSocket?.send(msg.codeUnits, InternetAddress("255.255.255.255"), presencePort);
        _presenceSocket?.send(msg.codeUnits, InternetAddress("192.168.43.255"), presencePort);
        _presenceSocket?.send(msg.codeUnits, InternetAddress("192.168.49.255"), presencePort);
      }
      _cleanupStalePeers();
    });
  }

  void _handlePeerPresence(String ip, String name) {
    // Evitamos agregarnos a nosotros mismos verificando interfaces locales si quisieramos,
    // pero como no sabemos nuestra IP segura, es mas facil que la UI filtre su propio nombre si quiere,
    // o simplemente ver nuestro nombre en la lista no hace daño.
    bool updated = false;
    if (!_peers.containsKey(ip)) {
      _peers[ip] = SwarmPeer(ip: ip, name: name, lastSeen: DateTime.now());
      updated = true;
    } else {
      _peers[ip]!.lastSeen = DateTime.now();
      if (_peers[ip]!.name != name) {
        // En caso que la IP cambie de dueño
        _peers[ip] = SwarmPeer(ip: ip, name: name, lastSeen: DateTime.now());
        updated = true;
      }
    }
    
    if (updated) {
      _emitPeers();
    }
  }

  void _cleanupStalePeers() {
    bool removed = false;
    final now = DateTime.now();
    _peers.removeWhere((ip, peer) {
      // Si no escuchamos al peer en 6 segundos, lo consideramos desconectado
      if (now.difference(peer.lastSeen).inSeconds > 6) {
        removed = true;
        return true;
      }
      return false;
    });

    if (removed) {
      _emitPeers();
    }
  }

  void _emitPeers() {
    _peersStreamController.add(_peers.values.toList());
  }

  // Actualizar preferencias de ruteo de audio para un Peer especifico
  void updatePeerPrefs(String ip, bool listen, bool speak) {
    if (_peers.containsKey(ip)) {
      _peers[ip]!.canHear = listen;
      _peers[ip]!.canSpeakTo = speak;
      _emitPeers();
    }
  }

  // Iniciar la red con rol de Host (Líder del enjambre)
  Future<void> startAsHost() async {
    // TCP: Escuchar conexiones de entrada (Handshake)
    _controlServer = await ServerSocket.bind(InternetAddress.anyIPv4, controlPort);
    _controlServer?.listen((Socket clientSocket) {
      clientSocket.listen((List<int> data) {
        String message = String.fromCharCodes(data);
        _controlStreamController.add("HOST_RECV: $message");
        clientSocket.write("ACCEPT");
      });
    });

    // UDP: Escuchar paquetes de Audio
    _audioSocket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, audioPort);
    _audioSocket?.listen((RawSocketEvent event) {
      if (event == RawSocketEvent.read) {
        Datagram? datagram = _audioSocket?.receive();
        if (datagram != null) {
          // Filtrado individual: Solo enviamos al stream si decidimos escuchar a esta IP
          String senderIp = datagram.address.address;
          if (_peers.containsKey(senderIp) && _peers[senderIp]!.canHear == false) {
             return; // Ignoramos a este usuario
          }
          _audioStreamController.add(datagram.data);
        }
      }
    });

    // UDP Discovery: Emitir presencia BIKESQUAD_HOST_HERE por Broadcast
    _discoverySocket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    _discoverySocket?.broadcastEnabled = true;
    
    _discoveryTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      const String msg = "BIKESQUAD_HOST_HERE";
      _discoverySocket?.send(msg.codeUnits, InternetAddress("255.255.255.255"), discoveryPort);
      _discoverySocket?.send(msg.codeUnits, InternetAddress("192.168.43.255"), discoveryPort);
      _discoverySocket?.send(msg.codeUnits, InternetAddress("192.168.49.255"), discoveryPort);
    });
  }

  // Descubrir y Unirse (Cliente)
  Future<void> discoverAndJoin() async {
    Completer<String> completer = Completer<String>();
    RawDatagramSocket listener = await RawDatagramSocket.bind(InternetAddress.anyIPv4, discoveryPort);
    
    Timer timeout = Timer(const Duration(seconds: 10), () {
       if (!completer.isCompleted) {
         listener.close();
         completer.completeError("No se encontró ningún Host activo en la red.");
       }
    });

    // 1. Método A: UDP Broadcast (Escuchar "BIKESQUAD_HOST_HERE")
    listener.listen((RawSocketEvent event) {
      if (event == RawSocketEvent.read) {
        Datagram? d = listener.receive();
        if (d != null) {
          String msg = String.fromCharCodes(d.data);
          if (msg == "BIKESQUAD_HOST_HERE") {
            String hostIp = d.address.address;
            if (!completer.isCompleted) {
               timeout.cancel();
               listener.close();
               completer.complete(hostIp);
            }
          }
        }
      }
    });

    // 2. Método B: TCP Ping Agresivo al Gateway (Para Android Hotspots estrictos que bloquean UDP)
    // En el 99% de los casos en Android, el creador del hotspot toma una de estas dos IPs base.
    final List<String> commonGateways = ["192.168.43.1", "192.168.49.1", "192.168.1.1"];
    for (String ip in commonGateways) {
       Socket.connect(ip, controlPort, timeout: const Duration(seconds: 2)).then((socket) {
          socket.close(); // Fue un éxito
          if (!completer.isCompleted) {
             timeout.cancel();
             listener.close();
             completer.complete(ip);
          }
       }).catchError((e) { /* Ignorar si falla el puerto en esta ip */ });
    }

    String hostIp = await completer.future;
    await joinAsClient(hostIp);
  }

  Future<void> joinAsClient(String hostIp) async {
    _controlClient = await Socket.connect(hostIp, controlPort, timeout: const Duration(seconds: 5));
    _controlClient?.write("JOIN_SWARM");
    _controlClient?.listen((List<int> data) {
      String message = String.fromCharCodes(data);
      _controlStreamController.add("CLIENT_RECV: $message");
    });

    // UDP: Inicializar socket de audio y escuchar
    _audioSocket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, audioPort);
    _audioSocket?.listen((RawSocketEvent event) {
      if (event == RawSocketEvent.read) {
        Datagram? datagram = _audioSocket?.receive();
        if (datagram != null) {
          // Filtrado individual
          String senderIp = datagram.address.address;
          if (_peers.containsKey(senderIp) && _peers[senderIp]!.canHear == false) {
             return; 
          }
          _audioStreamController.add(datagram.data);
        }
      }
    });
  }

  // Envia el paquete criptografico usando UNICAST a las IPs especificas permitidas
  void sendAudioPacket(List<int> encryptedPayload, {bool globalMute = false}) {
    if (globalMute) return;
    
    for (var peer in _peers.values) {
       if (peer.canSpeakTo) {
          _audioSocket?.send(encryptedPayload, InternetAddress(peer.ip), audioPort);
       }
    }
  }

  void dispose() {
    _presenceTimer?.cancel();
    _discoveryTimer?.cancel();
    _presenceSocket?.close();
    _discoverySocket?.close();
    _audioSocket?.close();
    _controlServer?.close();
    _controlClient?.close();
    _audioStreamController.close();
    _controlStreamController.close();
    _peersStreamController.close();
  }
}
