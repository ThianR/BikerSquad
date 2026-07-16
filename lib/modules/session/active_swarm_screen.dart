import 'package:flutter/material.dart';
import '../../core/network/network_service.dart';
import '../../core/models/peer.dart';
import '../../core/models/member.dart';
import '../../core/audio/audio_engine.dart';
import 'dart:async';
import 'package:wifi_iot/wifi_iot.dart';

import 'package:qr_flutter/qr_flutter.dart';
import '../../core/models/session_config.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import '../../core/services/foreground_task_handler.dart';
import 'package:flutter/services.dart';
import 'dart:io';
import 'package:wakelock_plus/wakelock_plus.dart';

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
  double _currentVolume = 1.0;

  final AudioEngine _audioEngine = AudioEngine();
  StreamSubscription? _micSub;
  StreamSubscription? _networkAudioSub;
  
  static const _multicastChannel = MethodChannel('com.thianr.bikersquad/multicast');

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable();
    _multicastChannel.invokeMethod('acquire');
    
    // Iniciar P2P Heartbeat
    widget.networkService.startPresence(widget.currentProfile.name);
    _initAudio();
    
    // Configurar y arrancar Foreground Service
    FlutterForegroundTask.addTaskDataCallback(_onReceiveTaskData);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _requestForegroundPermissions();
      _initForegroundService();
      _startForegroundService();
    });
  }

  void _onReceiveTaskData(Object data) {
    if (data == 'toggle_mute') {
      setState(() => globalMute = !globalMute);
      _updateNotificationState();
    } else if (data == 'disconnect') {
      _closeApplication();
    }
  }

  Future<void> _closeApplication() async {
    FlutterForegroundTask.stopService();
    await WakelockPlus.disable();
    await _multicastChannel.invokeMethod('release');
    SystemNavigator.pop();
    Future.delayed(const Duration(milliseconds: 500), () => exit(0));
  }

  Future<void> _requestForegroundPermissions() async {
    final NotificationPermission notificationPermissionStatus =
        await FlutterForegroundTask.checkNotificationPermission();
    if (notificationPermissionStatus != NotificationPermission.granted) {
      await FlutterForegroundTask.requestNotificationPermission();
    }
    
    // Ignorar optimizaciones de batería es clave para que el audio no se corte
    if (!await FlutterForegroundTask.isIgnoringBatteryOptimizations) {
      await FlutterForegroundTask.requestIgnoreBatteryOptimization();
    }
  }

  void _initForegroundService() {
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'bikersquad_swarm',
        channelName: 'Enjambre Activo',
        channelDescription: 'Mantiene activa la conexión de voz mientras la app está en segundo plano.',
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: true,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.repeat(5000),
        autoRunOnBoot: false,
        allowWakeLock: true,
        allowWifiLock: true,
      ),
    );
  }

  Future<void> _startForegroundService() async {
    if (await FlutterForegroundTask.isRunningService) {
      await FlutterForegroundTask.restartService();
    } else {
      await FlutterForegroundTask.startService(
        serviceId: 256,
        notificationTitle: 'Enjambre Activo - Conectado',
        notificationText: 'Toca para volver a la app',
        notificationButtons: [
          NotificationButton(id: 'btn_mute', text: globalMute ? 'Desmutear' : 'Mutear'),
          const NotificationButton(id: 'btn_disconnect', text: 'Desconectar'),
        ],
        callback: startCallback,
      );
    }
  }

  Future<void> _updateNotificationState() async {
    if (await FlutterForegroundTask.isRunningService) {
      await FlutterForegroundTask.updateService(
        notificationTitle: 'Enjambre Activo - Conectado',
        notificationText: 'Toca para volver a la app',
        notificationButtons: [
          NotificationButton(id: 'btn_mute', text: globalMute ? 'Desmutear' : 'Mutear'),
          const NotificationButton(id: 'btn_disconnect', text: 'Desconectar'),
        ],
      );
    }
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
    WakelockPlus.disable();
    _multicastChannel.invokeMethod('release');
    
    FlutterForegroundTask.removeTaskDataCallback(_onReceiveTaskData);
    FlutterForegroundTask.stopService();
    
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
      builder: (BuildContext c) {
        return Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          child: Container(
            padding: EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Color(0xFF1E1E1E), // Gris muy oscuro
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: Colors.orange.withOpacity(0.3), width: 1),
              boxShadow: [
                BoxShadow(
                  color: Colors.orange.withOpacity(0.2),
                  blurRadius: 40,
                  spreadRadius: -10,
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.qr_code_scanner, color: Colors.orange, size: 40),
                SizedBox(height: 16),
                Text(
                  "Enlazar a otro piloto",
                  style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: 8),
                Text(
                  "Pídele a tu compañero que escanee este código desde su aplicación.",
                  style: TextStyle(color: Colors.white60, fontSize: 14),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: 24),
                Container(
                  padding: EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: QrImageView(
                    data: widget.config.toQrString(),
                    version: QrVersions.auto,
                    size: 200.0,
                  ),
                ),
                SizedBox(height: 16),
                Text(
                  "SSID: ${widget.config.ssid}",
                  style: TextStyle(color: Colors.orangeAccent, fontWeight: FontWeight.w600),
                ),
                SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: TextButton(
                    onPressed: () => Navigator.pop(c),
                    style: TextButton.styleFrom(
                      backgroundColor: Colors.white10,
                      padding: EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    child: Text("CERRAR", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                  ),
                )
              ],
            ),
          ),
        );
      }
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
              icon: Icon(Icons.power_settings_new, color: Colors.redAccent),
              tooltip: "Salir de la app",
              onPressed: _closeApplication,
            )
          ],
        ),
        body: Stack(
          children: [
            StreamBuilder<List<SwarmPeer>>(
              stream: widget.networkService.peersStream,
              initialData: widget.networkService.currentPeers,
              builder: (context, snapshot) {
                final peers = snapshot.data ?? [];
                final otherPeers = peers;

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

                return Column(
                  children: [
                    Container(
                      margin: EdgeInsets.all(16),
                      padding: EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.05),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: Colors.white12),
                        boxShadow: [
                          BoxShadow(color: Colors.black26, blurRadius: 10, offset: Offset(0, 4))
                        ]
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              _buildGlobalControl(
                                icon: (globalMute && globalDeafen) ? Icons.do_not_disturb_on : Icons.check_circle,
                                color: (globalMute && globalDeafen) ? Colors.redAccent : Colors.greenAccent,
                                label: "Maestro",
                                onTap: () {
                                  bool state = !(globalMute && globalDeafen);
                                  setState(() {
                                    globalMute = state;
                                    globalDeafen = state;
                                  });
                                  _updateNotificationState();
                                }
                              ),
                              _buildGlobalControl(
                                icon: globalMute ? Icons.mic_off : Icons.mic,
                                color: globalMute ? Colors.redAccent : Colors.greenAccent,
                                label: "Mi Voz",
                                onTap: () {
                                  setState(() => globalMute = !globalMute);
                                  _updateNotificationState();
                                },
                              ),
                              _buildGlobalControl(
                                icon: globalDeafen ? Icons.headset_off : Icons.headset,
                                color: globalDeafen ? Colors.redAccent : Colors.greenAccent,
                                label: "Altavoz",
                                onTap: () => setState(() => globalDeafen = !globalDeafen),
                              ),
                            ]
                          ),
                          SizedBox(height: 12),
                          Row(
                            children: [
                              Icon(Icons.volume_down, color: Colors.white54),
                              Expanded(
                                child: Slider(
                                  value: _currentVolume,
                                  min: 0.0,
                                  max: 2.0,
                                  activeColor: Colors.orange,
                                  inactiveColor: Colors.white24,
                                  onChanged: (val) {
                                    setState(() => _currentVolume = val);
                                    _audioEngine.setVolume(val);
                                  },
                                ),
                              ),
                              Icon(Icons.volume_up, color: Colors.white54),
                            ],
                          ),
                          SizedBox(height: 12),
                          // Toggle para compartir audio de otras apps (Spotify, YouTube, etc.)
                          ValueListenableBuilder<bool>(
                            valueListenable: _audioEngine.shareAudioNotifier,
                            builder: (context, shareAudio, _) {
                              return Container(
                                padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                decoration: BoxDecoration(
                                  color: shareAudio ? Colors.orange.withValues(alpha: 0.15) : Colors.white.withValues(alpha: 0.05),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: shareAudio ? Colors.orange.withValues(alpha: 0.4) : Colors.white12,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      shareAudio ? Icons.music_note : Icons.mic,
                                      color: shareAudio ? Colors.orange : Colors.white54,
                                      size: 20,
                                    ),
                                    SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            shareAudio ? "Compartiendo Audio" : "Solo mi voz",
                                            style: TextStyle(
                                              color: shareAudio ? Colors.orange : Colors.white70,
                                              fontWeight: FontWeight.w600,
                                              fontSize: 13,
                                            ),
                                          ),
                                          Text(
                                            shareAudio
                                                ? "No se pausará la música (Calidad de llamada)"
                                                : "Pausa reproductores para transmitir voz nítida",
                                            style: TextStyle(color: Colors.white38, fontSize: 11),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Switch(
                                      value: shareAudio,
                                      activeThumbColor: Colors.orange,
                                      activeTrackColor: Colors.orange.withValues(alpha: 0.4),
                                      onChanged: (val) => _audioEngine.setShareAudio(val),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                          SizedBox(height: 12),
                          ElevatedButton.icon(
                            icon: Icon(Icons.qr_code_scanner, color: Colors.white),
                            label: Text("Enlazar a otro piloto", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.orange,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                              minimumSize: Size(double.infinity, 54),
                            ),
                            onPressed: _showQRDialog,
                          )
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView.builder(
                        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        itemCount: otherPeers.length,
                        itemBuilder: (context, index) {
                          final peer = otherPeers[index];
                          return Card(
                            margin: EdgeInsets.only(bottom: 12),
                            color: Colors.white10,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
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
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: Icon(
                                      (peer.canHear && peer.canSpeakTo) ? Icons.do_not_disturb_on : Icons.check_circle,
                                      color: (peer.canHear && peer.canSpeakTo) ? Colors.redAccent : Colors.greenAccent,
                                    ),
                                    tooltip: "Alternar todo",
                                    onPressed: () {
                                      bool turnOn = !(peer.canHear && peer.canSpeakTo);
                                      setState(() {
                                        peer.canHear = turnOn;
                                        peer.canSpeakTo = turnOn;
                                      });
                                      widget.networkService.updatePeerPrefs(peer.ip, peer.canHear, peer.canSpeakTo);
                                    },
                                  ),
                                  IconButton(
                                    icon: Icon(peer.canSpeakTo ? Icons.mic : Icons.mic_off, color: peer.canSpeakTo ? Colors.green : Colors.grey),
                                    tooltip: "Mi micrófono",
                                    onPressed: () {
                                      setState(() => peer.canSpeakTo = !peer.canSpeakTo);
                                      widget.networkService.updatePeerPrefs(peer.ip, peer.canHear, peer.canSpeakTo);
                                    },
                                  ),
                                  IconButton(
                                    icon: Icon(peer.canHear ? Icons.headset : Icons.headset_off, color: peer.canHear ? Colors.green : Colors.grey),
                                    tooltip: "Escucharlo",
                                    onPressed: () {
                                      setState(() => peer.canHear = !peer.canHear);
                                      widget.networkService.updatePeerPrefs(peer.ip, peer.canHear, peer.canSpeakTo);
                                    },
                                  ),
                                ],
                              ),
                              onTap: () => _showPeerSettings(context, peer),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
            // Indicador flotante de estado del microfono (solo visible cuando hay problemas)
            _buildMicStatusPill(),
          ],
        ),
      ),
    );
  }

  Widget _buildGlobalControl({required IconData icon, required Color color, required String label, required VoidCallback onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
        child: Column(
          children: [
            Container(
              padding: EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: color.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 28),
            ),
            SizedBox(height: 8),
            Text(label, style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  // Indicador flotante tipo pill que aparece solo si el microfono tiene problemas
  Widget _buildMicStatusPill() {
    return ValueListenableBuilder<MicStatus>(
      valueListenable: _audioEngine.micStatusNotifier,
      builder: (context, status, _) {
        // Solo visible cuando hay un problema
        if (status == MicStatus.active) {
          return const SizedBox.shrink();
        }

        final bool isReconnecting = status == MicStatus.reconnecting;
        final Color pillColor = isReconnecting ? Colors.orange : Colors.redAccent;
        final String message = isReconnecting ? "Reconectando microfono..." : "Microfono desconectado";
        final IconData icon = isReconnecting ? Icons.sync : Icons.mic_off;

        return Positioned(
          top: 12,
          left: 0,
          right: 0,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 400),
              curve: Curves.easeInOut,
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: pillColor.withValues(alpha: 0.9),
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(color: pillColor.withValues(alpha: 0.4), blurRadius: 12, spreadRadius: 1),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isReconnecting)
                    SizedBox(
                      width: 16, height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  else
                    Icon(icon, color: Colors.white, size: 16),
                  SizedBox(width: 8),
                  Text(message, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
