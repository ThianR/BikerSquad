import 'dart:async';
import 'dart:io';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:wifi_iot/wifi_iot.dart';
import 'dart:math';
import '../models/peer.dart';
import '../security/crypto_service.dart';
import '../security/encrypted_packet.dart';

// Servicio de Red: Gestion de Sockets UDP (Audio) y TCP (Control/Handshake)
// Añadido: Control de pares (Peers) por Broadcast UDP y Unicast de audio.
class NetworkService {
  int audioPort = 44444;
  int controlPort = 44445;
  int discoveryPort = 44446;
  int presencePort = 44447;

  // Criptografía y Jitter Buffer headers
  late final CryptoService _cryptoService;
  final int senderId = Random().nextInt(256);
  int _sequenceNumber = 0;

  NetworkService() {
    // Inicializar con una clave quemada para esta POC (32 bytes).
    // En el futuro, esto se debe derivar o intercambiar de forma segura.
    _cryptoService = CryptoService(List<int>.generate(32, (i) => i));
  }

  // Puerto de discovery SIEMPRE fijo: el cliente escucha aqui y el Host envia aqui.
  // No puede cambiar dinamicamente porque el cliente debe saber donde escuchar antes de unirse.
  static const int _kDiscoveryBroadcastPort = 44446;

  RawDatagramSocket? _audioSocket;
  RawDatagramSocket? _discoverySocket;
  RawDatagramSocket? _presenceSocket;
  ServerSocket? _controlServer;
  Socket? _controlClient;
  Timer? _discoveryTimer;
  Timer? _presenceTimer;

  String? _localUserName;
  String? _hostIp; // Si somos cliente, guardamos la IP del host
  final List<Socket> _connectedSockets = []; // Sockets TCP activos de clientes

  // Puerto fijo de presencia para evadir problemas de mutacion
  static const int _kPresencePort = 44447;

  // Mapa interno de Peers
  final Map<String, SwarmPeer> _peers = {};

  // Throttling de avisos WiFi: evitar spam de WIFI_WEAK
  DateTime? _lastWifiWeakEmit;
  bool _lastWifiWasStrong = true; // Asumimos que arranca con buena senal
  static const Duration _wifiWeakCooldown = Duration(minutes: 15);

  // Streams para exponer paquetes a la capa superior
  final StreamController<List<int>> _audioStreamController = StreamController<List<int>>.broadcast();
  Stream<List<int>> get audioStream => _audioStreamController.stream;

  final StreamController<String> _controlStreamController = StreamController<String>.broadcast();
  Stream<String> get controlStream => _controlStreamController.stream;

  // Stream para exponer la lista de pares conectados
  final StreamController<List<SwarmPeer>> _peersStreamController = StreamController<List<SwarmPeer>>.broadcast();
  Stream<List<SwarmPeer>> get peersStream => _peersStreamController.stream;
  
  // Snapshot actual de peers para inicializar la UI sin perder eventos previos
  List<SwarmPeer> get currentPeers => _peers.values.toList();

  // Activar presencia P2P (Se llama al unirse exitosamente)
  Future<void> startPresence(String userName) async {
    _localUserName = userName;
    
    // Usamos las conexiones TCP establecidas (Host -> Clientes, Cliente -> Host) 
    // para enviar Heartbeats garantizados, evadiendo fallos de UDP Unicast/Broadcast.

    // Emitir presencia constante (Heartbeat) via TCP
    _presenceTimer = Timer.periodic(const Duration(seconds: 2), (timer) async {
      // 1. Monitoreo de WiFi RSSI con throttling inteligente
      try {
        final signal = await WiFiForIoTPlugin.getCurrentSignalStrength();
        if (signal != null && signal < -80) {
          // Senal debil: emitir WIFI_WEAK solo si es la primera transicion
          // (estaba fuerte y ahora cayo) o si pasaron 15 minutos desde el ultimo aviso.
          final now = DateTime.now();
          final shouldEmit = _lastWifiWasStrong ||
              _lastWifiWeakEmit == null ||
              now.difference(_lastWifiWeakEmit!) >= _wifiWeakCooldown;
          
          if (shouldEmit) {
            _controlStreamController.add("WIFI_WEAK");
            _lastWifiWeakEmit = now;
          }
          _lastWifiWasStrong = false;
        } else if (signal != null && signal >= -80) {
          // Senal recuperada: reiniciar el ciclo de throttling
          _lastWifiWasStrong = true;
          _controlStreamController.add("WIFI_STRONG");
        }
      } catch (_) {
        // Ignorar si no hay permisos de ubicación
      }

      // 2. Presencia
      if (_localUserName != null) {
        String msg = "PEER_PRESENCE:$_localUserName\n";
        
        if (_hostIp != null) {
           // Somos Cliente: enviar presencia al Host via TCP
           try { _controlClient?.write(msg); } catch (_) {}
        } else {
           // Somos Host: enviar presencia a todos los Clientes conectados via TCP
           for (var socket in List.from(_connectedSockets)) {
              try { socket.write(msg); } catch (_) {}
           }
        }
      }
      _cleanupStalePeers();
      // Emitir el estado actual de peers en cada ciclo para mantener la UI sincronizada
      _emitPeers();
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

  Map<String, int> getActivePorts() {
    return {
      'audioPort': audioPort,
      'controlPort': controlPort,
      'discoveryPort': discoveryPort,
      'presencePort': presencePort,
    };
  }

  Future<RawDatagramSocket> _bindUdpWithFallback(int preferredPort, {int maxRetries = 5}) async {
    for (int i = 0; i < maxRetries; i++) {
      try {
        return await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          preferredPort + i,
        );
      } catch (e) {
        if (i == maxRetries - 1) rethrow;
      }
    }
    throw SocketException("No se pudo hacer bind al puerto UDP");
  }

  Future<ServerSocket> _bindTcpWithFallback(int preferredPort, {int maxRetries = 5}) async {
    for (int i = 0; i < maxRetries; i++) {
      try {
        return await ServerSocket.bind(InternetAddress.anyIPv4, preferredPort + i);
      } catch (e) {
        if (i == maxRetries - 1) rethrow;
      }
    }
    throw SocketException("No se pudo hacer bind al puerto TCP");
  }

  // Iniciar la red con rol de Host (Lider del enjambre)
  Future<void> startAsHost({String? userName}) async {
    if (userName != null) _localUserName = userName;
    // TCP: Escuchar conexiones de entrada (Handshake)
    _controlServer = await _bindTcpWithFallback(controlPort);
    controlPort = _controlServer!.port;
    
    _controlServer?.listen((Socket clientSocket) {
      String clientIp = clientSocket.remoteAddress.address;
      if (!_connectedSockets.contains(clientSocket)) {
        _connectedSockets.add(clientSocket);
      }
      
      // Buffer para mensajes incompletos (TCP puede fragmentar o concatenar)
      String _buffer = "";
      
      clientSocket.listen((List<int> data) {
        _buffer += String.fromCharCodes(data);
        
        // Procesar cada linea completa separada por \n
        List<String> lines = _buffer.split("\n");
        _buffer = lines.removeLast(); // El ultimo puede estar incompleto
        
        for (String message in lines) {
          if (message.isEmpty) continue;
          
          if (message.startsWith("PEER_PRESENCE:")) {
              String peerName = message.split(":")[1];
              _handlePeerPresence(clientIp, peerName);
              // Relay a los demas clientes (para grupos de 3+ integrantes)
              for (var socket in List.from(_connectedSockets)) {
                  if (socket != clientSocket) {
                     try { socket.write("PEER_PRESENCE_RELAY:$clientIp:$peerName\n"); } catch (_) {}
                  }
              }
          } else if (message == "JOIN_SWARM") {
              // Confirmar union y enviar presencia del Host inmediatamente
              try {
                 clientSocket.write("ACCEPT\n");
                 if (_localUserName != null) {
                    clientSocket.write("PEER_PRESENCE:$_localUserName\n");
                 }
                 clientSocket.flush();
              } catch (_) {}
          } else {
              _controlStreamController.add("HOST_RECV: $message");
          }
        }
      }, onDone: () {
         _connectedSockets.remove(clientSocket);
         // Dejamos que _cleanupStalePeers lo elimine si no se reconecta en 6 segundos
      }, onError: (e) {
         _connectedSockets.remove(clientSocket);
      });
    });

    // UDP: Escuchar paquetes de Audio
    _audioSocket = await _bindUdpWithFallback(audioPort);
    audioPort = _audioSocket!.port;

    _audioSocket?.listen((RawSocketEvent event) {
      if (event == RawSocketEvent.read) {
        Datagram? datagram = _audioSocket?.receive();
        if (datagram != null) {
          String senderIp = datagram.address.address;
          if (_peers.containsKey(senderIp) && _peers[senderIp]!.canHear == false) {
             return; 
          }
          
          // REBOTE DE AUDIO (RELAY): Para evadir el AP Isolation, el Host reenvia
          // el paquete de audio a todos los demas clientes del enjambre.
          final activeIps = _connectedSockets.map((s) => s.remoteAddress.address).toSet();
          for (String clientIp in activeIps) {
             if (clientIp != senderIp) {
                 _audioSocket?.send(datagram.data, InternetAddress(clientIp), audioPort);
             }
          }

          _audioStreamController.add(datagram.data);
        }
      }
    });

    // UDP Discovery: El Host emite su presencia en el puerto de discovery fijo.
    // Se usa un socket separado en puerto efimero para ENVIAR (no para recibir).
    _discoverySocket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    _discoverySocket?.broadcastEnabled = true;
    
    _discoveryTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      const String msg = "BIKESQUAD_HOST_HERE";
      // Enviar siempre al puerto de discovery FIJO para que los clientes puedan escuchar ahi
      _discoverySocket?.send(msg.codeUnits, InternetAddress("255.255.255.255"), _kDiscoveryBroadcastPort);
      _discoverySocket?.send(msg.codeUnits, InternetAddress("192.168.43.255"), _kDiscoveryBroadcastPort);
      _discoverySocket?.send(msg.codeUnits, InternetAddress("192.168.49.255"), _kDiscoveryBroadcastPort);
      _discoverySocket?.send(msg.codeUnits, InternetAddress("172.20.10.255"), _kDiscoveryBroadcastPort);
    });
  }

  // Descubrir y Unirse (Cliente)
  Future<void> discoverAndJoin({String? hostIps, String? userName, Function(String step)? onProgress}) async {
    if (userName != null) _localUserName = userName; // Asignar antes del handshake
    if (hostIps != null) _hostIp = hostIps; // Guardamos temporalmente para la lista de prueba
    onProgress?.call("discovery");
    
    // El cliente DEBE escuchar en el puerto fijo de discovery (44446)
    // para recibir los broadcasts que el Host envia a ese puerto.
    RawDatagramSocket listener = await _bindUdpWithFallback(_kDiscoveryBroadcastPort, maxRetries: 3);

    Completer<String> ipCompleter = Completer<String>();

    // 1. Preparar la lista de IPs candidatas ANTES de crear el timer
    final List<String> commonGateways = ["192.168.43.1", "192.168.49.1", "192.168.1.1"];
    
    // Anadir IPs explicitas recibidas del Host via QR
    if (_hostIp != null && _hostIp!.isNotEmpty) {
       for (String ip in _hostIp!.split(",")) {
          if (!commonGateways.contains(ip)) {
             commonGateways.add(ip);
          }
       }
    }
    
    // Extraer el verdadero Gateway IP
    try {
      final gatewayIp = await NetworkInfo().getWifiGatewayIP();
      if (gatewayIp != null && gatewayIp.isNotEmpty && gatewayIp != "0.0.0.0") {
         if (!commonGateways.contains(gatewayIp)) {
            commonGateways.insert(0, gatewayIp);
         }
      }
    } catch (_) {}
    
    // Extraccion dinamica: Los hotspots Android siempre asignan .1 al creador.
    try {
      final interfaces = await NetworkInterface.list();
      for (var iface in interfaces) {
        for (var addr in iface.addresses) {
           if (addr.type == InternetAddressType.IPv4 && !addr.isLoopback) {
              String ipStr = addr.address;
              if (ipStr.startsWith("192.") || ipStr.startsWith("10.") || ipStr.startsWith("172.")) {
                 List<String> parts = ipStr.split(".");
                 parts[3] = "1";
                 String gatewayIp = parts.join(".");
                 if (!commonGateways.contains(gatewayIp)) {
                    commonGateways.add(gatewayIp);
                 }
              }
           }
        }
      }
    } catch (_) {}

    // 2. Timer global de timeout (ahora commonGateways ya esta poblada)
    Timer timeout = Timer(const Duration(seconds: 20), () {
       if (!ipCompleter.isCompleted) {
         listener.close();
         ipCompleter.completeError("Timeout TCP 20s. IPs probadas: ${commonGateways.join(', ')}. Puerto: $controlPort");
       }
    });

    // 3. Metodo A: UDP Broadcast (Escuchar "BIKESQUAD_HOST_HERE")
    listener.listen((RawSocketEvent event) {
      if (event == RawSocketEvent.read) {
        Datagram? d = listener.receive();
        if (d != null) {
          String msg = String.fromCharCodes(d.data);
          if (msg == "BIKESQUAD_HOST_HERE") {
            String hostIp = d.address.address;
            if (!ipCompleter.isCompleted) {
               timeout.cancel();
               listener.close();
               ipCompleter.complete(hostIp);
            }
          }
        }
      }
    });

    // 4. Metodo B: TCP Ping en rafaga a todas las IPs candidatas
    for (String ip in commonGateways) {
       Socket.connect(ip, controlPort, timeout: const Duration(seconds: 5)).then((socket) {
          socket.close();
          if (!ipCompleter.isCompleted) {
             timeout.cancel();
             listener.close();
             ipCompleter.complete(ip);
          }
       }).catchError((e) { /* Ignorar si falla el puerto en esta ip */ });
    }

    String hostIp = await ipCompleter.future;
    await joinAsClient(hostIp, userName: _localUserName, onProgress: onProgress);
  }

  Future<void> joinAsClient(String hostIp, {String? userName, Function(String step)? onProgress}) async {
    _hostIp = hostIp;
    if (userName != null) _localUserName = userName; // Garantizar nombre disponible antes del ACCEPT
    onProgress?.call("handshake");
    _controlClient = await Socket.connect(hostIp, controlPort, timeout: const Duration(seconds: 5));
    _controlClient?.write("JOIN_SWARM\n");
    await _controlClient?.flush();
    
    // Buffer para mensajes incompletos (TCP puede fragmentar o concatenar)
    String _clientBuffer = "";
    
    _controlClient?.listen((List<int> data) {
      _clientBuffer += String.fromCharCodes(data);
      
      // Procesar cada linea completa separada por \n
      List<String> lines = _clientBuffer.split("\n");
      _clientBuffer = lines.removeLast(); // El ultimo puede estar incompleto
      
      for (String message in lines) {
        if (message.isEmpty) continue;
        if (message == "ACCEPT") {
            // Host confirmo la union: enviar presencia inmediatamente
            if (_localUserName != null) {
               try { 
                 _controlClient?.write("PEER_PRESENCE:$_localUserName\n"); 
                 _controlClient?.flush();
               } catch (_) {}
            }
        } else if (message.startsWith("PEER_PRESENCE:")) {
           String peerName = message.split(":")[1];
           _handlePeerPresence(_hostIp!, peerName);
        } else if (message.startsWith("PEER_PRESENCE_RELAY:")) {
           List<String> parts = message.split(":");
           if (parts.length >= 3) {
              String relayedIp = parts[1];
              String relayedName = parts[2];
              _handlePeerPresence(relayedIp, relayedName);
           }
        } else {
           _controlStreamController.add("CLIENT_RECV: $message");
        }
      }
    }, onError: (e) {
      // Ignorar errores de socket (Broken pipe) sin crashear la app
      _controlStreamController.add("HOST_DISCONNECTED");
    }, onDone: () {
      // Conexion terminada con el Host
      _controlStreamController.add("HOST_DISCONNECTED");
    });

    // UDP: Inicializar socket de audio y escuchar
    _audioSocket = await _bindUdpWithFallback(audioPort);
    audioPort = _audioSocket!.port;
    
    _audioSocket?.listen((RawSocketEvent event) {
      if (event == RawSocketEvent.read) {
        Datagram? datagram = _audioSocket?.receive();
        if (datagram != null) {
          // Filtrado individual
          String senderIp = datagram.address.address;
          if (_peers.containsKey(senderIp) && _peers[senderIp]!.canHear == false) {
             return; 
          }
          
          try {
             // 1. Parsear el paquete en formato Wire
             final packet = EncryptedPacket.fromBytes(datagram.data);
             
             // 2. Descifrar el Opus Payload
             final opusPayload = _cryptoService.decryptPacket(packet);
             
             // 3. Empaquetar y enviarlo al Motor de Audio (JitterMixer)
             // Formato interno hacia la capa nativa (Dart -> Java): [1 byte SenderId] [N bytes Opus]
             final payload = <int>[packet.senderId, ...opusPayload];
             _audioStreamController.add(payload);
          } catch (e) {
             // Paquete corrupto, manipulado o descifrado fallido.
             // Se ignora silenciosamente.
          }
        }
      }
    });
  }

  // Envia el paquete de audio crudo (ahora Opus Payload) usando UNICAST y cifrado GCM
  void sendAudioPacket(List<int> opusPayload, {bool globalMute = false}) {
    if (globalMute) return;
    
    // Cifrar el Opus Payload
    _sequenceNumber = (_sequenceNumber + 1) & 0xFFFF; // Wrap around a 16-bit
    final packet = _cryptoService.encryptPacket(
      opusPayload, 
      senderId: senderId, 
      sequenceNumber: _sequenceNumber
    );
    final wireData = packet.toBytes();
    
    // Si somos Cliente, solo podemos hablarle al Host (y el Host se encarga del Relay)
    if (_hostIp != null) {
       if (_peers.containsKey(_hostIp) && _peers[_hostIp]!.canSpeakTo == false) return;
       _audioSocket?.send(wireData, InternetAddress(_hostIp!), audioPort);
       return;
    }
    
    // Si somos Host, le enviamos nuestro audio cifrado a todos los clientes permitidos
    final activeIps = _connectedSockets.map((s) => s.remoteAddress.address).toSet();
    for (String clientIp in activeIps) {
       if (!_peers.containsKey(clientIp) || _peers[clientIp]!.canSpeakTo) {
          _audioSocket?.send(wireData, InternetAddress(clientIp), audioPort);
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
