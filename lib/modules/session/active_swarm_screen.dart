import 'package:flutter/material.dart';
import '../../core/network/network_service.dart';
import '../../core/models/peer.dart';
import '../../core/models/member.dart';
import '../../core/audio/audio_engine.dart';
import 'dart:async';
import 'package:wifi_iot/wifi_iot.dart';

import 'package:qr_flutter/qr_flutter.dart';
import '../../core/models/session_config.dart';

class ActiveSwarmScreen extends StatefulWidget {
  final NetworkService networkService;
  final Member currentProfile;
  final SessionConfig config;

  const ActiveSwarmScreen({
    Key? key,
    required this.networkService,
    required this.currentProfile,
    required this.config,
  }) : super(key: key);

  @override
  _ActiveSwarmScreenState createState() => _ActiveSwarmScreenState();
}

class _ActiveSwarmScreenState extends State<ActiveSwarmScreen> {
  bool globalMute = false;
  bool globalDeafen = false;

  final AudioEngine _audioEngine = AudioEngine();
  StreamSubscription? _micSub;
  StreamSubscription? _networkAudioSub;

  @override
  void initState() {
    super.initState();
    // Iniciar P2P Heartbeat
    widget.networkService.startPresence(widget.currentProfile.name);
    _initAudio();
  }

  Future<void> _initAudio() async {
    await _audioEngine.initializeEngine();
    
    // Capturar voz del micrófono local (solo cuando habla gracias al VAD) 
    // y enviarlo por la red (Unicast al Host/Clientes)
    await _audioEngine.startCapture();
    _micSub = _audioEngine.encodedAudioStream.listen((audioChunk) {
      if (!globalMute) {
        widget.networkService.sendAudioPacket(audioChunk, globalMute: globalMute);
      }
    });

    // Recibir voz de la red y reproducirla en el altavoz
    _networkAudioSub = widget.networkService.audioStream.listen((audioChunk) {
      if (!globalDeafen) {
        _audioEngine.playOpusAudio(audioChunk);
      }
    });
  }

  @override
  void dispose() {
    _micSub?.cancel();
    _networkAudioSub?.cancel();
    _audioEngine.dispose();
    // Restaurar enrutamiento normal de red (devolver trafico a datos moviles)
    WiFiForIoTPlugin.forceWifiUsage(false).catchError((_) => false);
    super.dispose();
  }

  void _showPeerSettings(BuildContext context, SwarmPeer peer) {
    showModalBottomSheet(
      context: context,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      backgroundColor: Colors.grey[900],
      builder: (BuildContext bc) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setModalState) {
            return Padding(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text("Piloto: ${peer.name}", style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.orange)),
                  Text("IP: ${peer.ip}", style: TextStyle(color: Colors.white54)),
                  SizedBox(height: 24),
                  SwitchListTile(
                    title: Text("Escuchar a este piloto"),
                    subtitle: Text("Recibir su canal de voz"),
                    activeTrackColor: Colors.orange.withValues(alpha: 0.5),
                    activeThumbColor: Colors.orange, // Mantener o usar ThemeData.
                    value: peer.canHear,
                    onChanged: (bool value) {
                      setModalState(() => peer.canHear = value);
                      widget.networkService.updatePeerPrefs(peer.ip, peer.canHear, peer.canSpeakTo);
                    },
                  ),
                  SwitchListTile(
                    title: Text("Hablar a este piloto"),
                    subtitle: Text("Enviar tu voz a su canal"),
                    activeTrackColor: Colors.orange.withValues(alpha: 0.5),
                    activeThumbColor: Colors.orange,
                    value: peer.canSpeakTo,
                    onChanged: (bool value) {
                      setModalState(() => peer.canSpeakTo = value);
                      widget.networkService.updatePeerPrefs(peer.ip, peer.canHear, peer.canSpeakTo);
                    },
                  ),
                ],
              ),
            );
          }
        );
      }
    );
  }

  void _showQRDialog() {
    showDialog(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: Colors.grey[900],
        title: Text("QR de Conexión", style: TextStyle(color: Colors.white)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text("SSID: ${widget.config.ssid}", style: TextStyle(color: Colors.white70)),
            SizedBox(height: 16),
            Container(
              padding: EdgeInsets.all(12),
              color: Colors.white, // Fondo blanco asegurado para el renderizado del QR
              child: QrImageView(
                data: widget.config.toQrString(),
                version: QrVersions.auto,
                size: 200.0,
                // Usando renderizado por defecto para evitar bugs de colores en la lib externa
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            child: Text("CERRAR"),
            onPressed: () => Navigator.pop(c),
          )
        ],
      )
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          widget.networkService.dispose();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text("Enjambre Activo"),
          actions: [
            IconButton(
              icon: Icon(Icons.qr_code),
              onPressed: _showQRDialog,
            ),
            IconButton(
              icon: Icon(globalMute ? Icons.mic_off : Icons.mic, color: globalMute ? Colors.red : Colors.green),
              onPressed: () {
                setState(() => globalMute = !globalMute);
              },
            ),
            IconButton(
              icon: Icon(globalDeafen ? Icons.headset_off : Icons.headset, color: globalDeafen ? Colors.red : Colors.green),
              onPressed: () {
                setState(() => globalDeafen = !globalDeafen);
              },
            ),
          ],
        ),
        body: StreamBuilder<List<SwarmPeer>>(
          stream: widget.networkService.peersStream,
          initialData: widget.networkService.currentPeers,
          builder: (context, snapshot) {
            final peers = snapshot.data ?? [];
            // Removemos el filtro por nombre estricto para evitar bugs si Google Backup 
            // sincronizo el mismo perfil (SharedPreferences) en dos telefonos del mismo dueño.
            // Asi garantizamos que si se reciben los paquetes, siempre se muestren en la UI.
            final otherPeers = peers;

            // Si somos el único en la red (o el Host esperando y no llega nadie), mostramos siempre el QR
            if (otherPeers.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(32.0),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      CircularProgressIndicator(color: Colors.orange),
                      SizedBox(height: 24),
                      Text("Esperando compañeros...", textAlign: TextAlign.center, style: TextStyle(color: Colors.orange, fontSize: 18, fontWeight: FontWeight.bold)),
                      SizedBox(height: 12),
                      Text("Pide a un compañero que escanee este código.", textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
                      SizedBox(height: 24),
                      Container(
                        padding: EdgeInsets.all(12),
                        color: Colors.white,
                        child: QrImageView(
                          data: widget.config.toQrString(),
                          version: QrVersions.auto,
                          size: 200.0,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }

            return ListView.builder(
              padding: EdgeInsets.all(16),
              itemCount: otherPeers.length,
              itemBuilder: (context, index) {
                final peer = otherPeers[index];
                return Card(
                  margin: EdgeInsets.only(bottom: 12),
                  color: Colors.white10,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  child: ListTile(
                    contentPadding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                    leading: CircleAvatar(
                      backgroundColor: Colors.orange,
                      child: Icon(Icons.person, color: Colors.white),
                    ),
                    title: Text(peer.name, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                    subtitle: Row(
                      children: [
                        if (!peer.canHear) Icon(Icons.volume_off, size: 16, color: Colors.red),
                        if (!peer.canSpeakTo) Icon(Icons.mic_off, size: 16, color: Colors.red),
                        if (peer.canHear && peer.canSpeakTo) Text("Ajustes por defecto", style: TextStyle(color: Colors.white54)),
                      ],
                    ),
                    trailing: Icon(Icons.settings, color: Colors.white38),
                    onTap: () => _showPeerSettings(context, peer),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
