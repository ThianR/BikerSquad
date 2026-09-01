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
  StreamSubscription? _controlSub;
  
  static const _multicastChannel = MethodChannel('com.thianr.bikersquad/multicast');

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable();
    _multicastChannel.invokeMethod('acquire');
    
    // Iniciar P2P Heartbeat
    widget.networkService.startPresence(widget.currentProfile.name);
    _initAudio();
    
    _controlSub = widget.networkService.controlStream.listen((event) {
      if (event == "HOST_DISCONNECTED") {
        _handleHostDisconnected();
      } else if (event == "WIFI_WEAK") {
        _showWifiWarning();
      }
    });
    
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

  void _handleHostDisconnected() {
    if (!mounted) return;
    _closeApplication(); // Opcionalmente pop(context) si no cerramos la app entera
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.grey[900],
        title: const Text('Conexión Perdida', style: TextStyle(color: Colors.orange)),
        content: const Text('El Host ha abandonado la sesión o se ha perdido la conexión de red.', style: TextStyle(color: Colors.white70)),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
            },
            child: const Text('Aceptar', style: TextStyle(color: Colors.orange)),
          ),
        ],
      ),
    );
  }

  void _showWifiWarning() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Señal WiFi débil. El audio podría entrecortarse.'),
        backgroundColor: Colors.orange,
        duration: Duration(seconds: 3),
      ),
    );
  }

  @override
  void dispose() {
    WakelockPlus.disable();
    _multicastChannel.invokeMethod('release');
    
    FlutterForegroundTask.removeTaskDataCallback(_onReceiveTaskData);
    FlutterForegroundTask.stopService();
    
    _micSub?.cancel();
    _networkAudioSub?.cancel();
    _controlSub?.cancel();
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
                  Row(
                    children: [
                      Expanded(
                        child: _buildActionCard(
                          icon: peer.canHear ? Icons.headset : Icons.headset_off,
                          isActive: peer.canHear,
                          label: "Escucharlo",
                          onTap: () {
                            setModalState(() => peer.canHear = !peer.canHear);
                            setState(() {}); // Actualiza la lista de fondo
                            widget.networkService.updatePeerPrefs(peer.ip, peer.canHear, peer.canSpeakTo);
                          }
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: _buildActionCard(
                          icon: peer.canSpeakTo ? Icons.mic : Icons.mic_off,
                          isActive: peer.canSpeakTo,
                          label: "Mi micrófono",
                          onTap: () {
                            setModalState(() => peer.canSpeakTo = !peer.canSpeakTo);
                            setState(() {});
                            widget.networkService.updatePeerPrefs(peer.ip, peer.canHear, peer.canSpeakTo);
                          }
                        ),
                      ),
                    ]
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: _buildActionCard(
                      icon: (peer.canHear && peer.canSpeakTo) ? Icons.do_not_disturb_on : Icons.check_circle,
                      isActive: !(peer.canHear && peer.canSpeakTo),
                      label: (peer.canHear && peer.canSpeakTo) ? "Silenciar Todo" : "Activar Todo",
                      onTap: () {
                        bool turnOn = !(peer.canHear && peer.canSpeakTo);
                        setModalState(() {
                          peer.canHear = turnOn;
                          peer.canSpeakTo = turnOn;
                        });
                        setState(() {});
                        widget.networkService.updatePeerPrefs(peer.ip, peer.canHear, peer.canSpeakTo);
                      }
                    ),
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
        backgroundColor: const Color(0xFF121212),
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          title: const Text("Enjambre Activo", style: TextStyle(fontWeight: FontWeight.bold)),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onLongPress: _closeApplication,
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  height: 64,
                  decoration: BoxDecoration(
                    color: Colors.redAccent.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.redAccent.withOpacity(0.3)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.power_settings_new_rounded, color: Colors.redAccent, size: 28),
                      const SizedBox(width: 12),
                      const Text("Mantener presionado para desconectar", style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold, fontSize: 15)),
                    ],
                  ),
                ),
              ),
            ),
          ),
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
                          const CircularProgressIndicator(color: Colors.orangeAccent),
                          const SizedBox(height: 32),
                          const Text("Esperando compañeros...", textAlign: TextAlign.center, style: TextStyle(color: Colors.orangeAccent, fontSize: 24, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 12),
                          const Text("Pide a un compañero que escanee este código para unirse a tu enjambre.", textAlign: TextAlign.center, style: TextStyle(color: Colors.white54, fontSize: 16)),
                          const SizedBox(height: 32),
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(24),
                            ),
                            child: QrImageView(
                              data: widget.config.toQrString(),
                              version: QrVersions.auto,
                              size: 220.0,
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
                      margin: const EdgeInsets.all(16),
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E1E1E),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: Colors.white.withOpacity(0.05)),
                        boxShadow: [
                          BoxShadow(color: Colors.black.withOpacity(0.5), blurRadius: 20, offset: const Offset(0, 10))
                        ]
                      ),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: _buildActionCard(
                                  icon: (globalMute && globalDeafen) ? Icons.do_not_disturb_on : Icons.check_circle,
                                  isActive: !(globalMute && globalDeafen),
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
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _buildActionCard(
                                  icon: globalMute ? Icons.mic_off : Icons.mic,
                                  isActive: !globalMute,
                                  label: "Mi Voz",
                                  onTap: () {
                                    setState(() => globalMute = !globalMute);
                                    _updateNotificationState();
                                  },
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _buildActionCard(
                                  icon: globalDeafen ? Icons.headset_off : Icons.headset,
                                  isActive: !globalDeafen,
                                  label: "Altavoz",
                                  onTap: () => setState(() => globalDeafen = !globalDeafen),
                                ),
                              ),
                            ]
                          ),
                          const SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.05),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Row(
                              children: [
                                _buildVolumeBtn(Icons.remove, () {
                                  double newVol = (_currentVolume - 0.2).clamp(0.0, 2.0);
                                  setState(() => _currentVolume = newVol);
                                  _audioEngine.setVolume(newVol);
                                }),
                                Expanded(
                                  child: Center(
                                    child: Text(
                                      "Volumen ${(_currentVolume * 100).round()}%",
                                      style: const TextStyle(color: Colors.white70, fontSize: 16, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                ),
                                _buildVolumeBtn(Icons.add, () {
                                  double newVol = (_currentVolume + 0.2).clamp(0.0, 2.0);
                                  setState(() => _currentVolume = newVol);
                                  _audioEngine.setVolume(newVol);
                                }),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          ValueListenableBuilder<bool>(
                            valueListenable: _audioEngine.shareAudioNotifier,
                            builder: (context, shareAudio, _) {
                              return InkWell(
                                onTap: () => _audioEngine.setShareAudio(!shareAudio),
                                borderRadius: BorderRadius.circular(16),
                                child: Container(
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: shareAudio ? Colors.orange.withValues(alpha: 0.15) : Colors.white.withValues(alpha: 0.05),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: shareAudio ? Colors.orange.withValues(alpha: 0.4) : Colors.white12,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(12),
                                        decoration: BoxDecoration(
                                          color: shareAudio ? Colors.orange.withValues(alpha: 0.2) : Colors.white10,
                                          shape: BoxShape.circle,
                                        ),
                                        child: Icon(
                                          shareAudio ? Icons.music_note : Icons.mic,
                                          color: shareAudio ? Colors.orange : Colors.white54,
                                          size: 28,
                                        ),
                                      ),
                                      const SizedBox(width: 16),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              shareAudio ? "Compartiendo Audio" : "Solo mi voz",
                                              style: TextStyle(
                                                color: shareAudio ? Colors.orange : Colors.white,
                                                fontWeight: FontWeight.bold,
                                                fontSize: 16,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              shareAudio
                                                  ? "Modo llamada: no se pausa la música"
                                                  : "Modo nítido: pausa la música al hablar",
                                              style: const TextStyle(color: Colors.white54, fontSize: 13),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: 16),
                          ElevatedButton.icon(
                            icon: const Icon(Icons.qr_code_scanner, color: Colors.white, size: 28),
                            label: const Text("Enlazar a otro piloto", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.orange,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                              minimumSize: const Size(double.infinity, 64),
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
                          return Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1E1E1E),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: Colors.white.withOpacity(0.05)),
                            ),
                            child: ListTile(
                              contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                              leading: Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.orangeAccent.withOpacity(0.2),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.person_rounded, color: Colors.orangeAccent),
                              ),
                              title: Text(peer.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Colors.white)),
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
                                  Icon(peer.canSpeakTo ? Icons.mic : Icons.mic_off, color: peer.canSpeakTo ? Colors.orangeAccent : Colors.white38, size: 24),
                                  const SizedBox(width: 12),
                                  Icon(peer.canHear ? Icons.headset : Icons.headset_off, color: peer.canHear ? Colors.orangeAccent : Colors.white38, size: 24),
                                  const SizedBox(width: 8),
                                  const Icon(Icons.chevron_right, color: Colors.white24, size: 28),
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

  Widget _buildActionCard({required IconData icon, required bool isActive, required String label, required VoidCallback onTap}) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          padding: const EdgeInsets.symmetric(vertical: 16.0),
          decoration: BoxDecoration(
            color: isActive ? Colors.orange.withValues(alpha: 0.15) : Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isActive ? Colors.orange.withValues(alpha: 0.5) : Colors.white12,
            ),
          ),
          child: Column(
            children: [
              Icon(icon, color: isActive ? Colors.orange : Colors.white54, size: 32),
              const SizedBox(height: 8),
              Text(label, style: TextStyle(color: isActive ? Colors.orange : Colors.white54, fontSize: 13, fontWeight: FontWeight.bold)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVolumeBtn(IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        width: 72,
        height: 64,
        alignment: Alignment.center,
        child: Icon(icon, color: Colors.orangeAccent, size: 36),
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
