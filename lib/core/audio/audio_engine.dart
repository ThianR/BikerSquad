import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:audio_session/audio_session.dart';
import 'package:permission_handler/permission_handler.dart';

// Estados observables del microfono para la UI
enum MicStatus { active, lost, reconnecting }

// Motor de Audio con captura y reproducción nativa.
// Usa un MethodChannel/EventChannel nativo para no solicitar foco de audio
// y así no pausar Spotify/YouTube.
class AudioEngine {
  // Canales nativos para la captura de audio
  static const _captureMethod = MethodChannel('com.thianr.bikersquad/audio_capture');
  static const _captureStream = EventChannel('com.thianr.bikersquad/audio_capture_stream');

  // Stream para exponer audio de microfono que ya paso el filtro VAD.
  final StreamController<List<int>> _microphoneController = StreamController<List<int>>.broadcast();
  Stream<List<int>> get encodedAudioStream => _microphoneController.stream;

  StreamSubscription? _nativeAudioSub;

  final double _vadThreshold = 80.0;
  bool _isEngineReady = false;
  double _intercomVolume = 1.0;
  
  bool _isIntentionalStop = false;
  bool _isRestarting = false;
  StreamSubscription? _interruptionSub;

  // Estado observable del microfono para que la UI reaccione
  final ValueNotifier<MicStatus> micStatusNotifier = ValueNotifier<MicStatus>(MicStatus.active);

  // Modo de captura: false = Solo mi voz (con AEC nativo), true = Compartir audio (sin AEC)
  final ValueNotifier<bool> shareAudioNotifier = ValueNotifier<bool>(false);

  // Heartbeat: marca de tiempo del ultimo chunk de audio recibido del microfono
  DateTime _lastMicDataTime = DateTime.now();
  Timer? _heartbeatTimer;
  static const _heartbeatInterval = Duration(seconds: 4);
  static const _micSilenceThreshold = Duration(seconds: 6);

  void setVolume(double volume) {
    _intercomVolume = volume;
  }

  // Alterna entre modo 'Solo mi voz' y 'Compartir audio'.
  // Reinicia la captura con el nuevo AudioSource.
  Future<void> setShareAudio(bool share) async {
    shareAudioNotifier.value = share;
    if (_isEngineReady && !_isIntentionalStop) {
      await startCapture();
    }
  }

  // Inicializa el hardware de reproduccion (NO el de captura).
  // La captura se maneja por nuestro plugin nativo propio.
  Future<void> initializeEngine() async {
    // Solicitar permiso de bluetooth para Android 12+ (para el ruteo SCO nativo)
    await Permission.bluetoothConnect.request();

    final session = await AudioSession.instance;
    await session.configure(AudioSessionConfiguration(
      avAudioSessionCategory: AVAudioSessionCategory.playAndRecord,
      avAudioSessionCategoryOptions: AVAudioSessionCategoryOptions.allowBluetooth | AVAudioSessionCategoryOptions.defaultToSpeaker | AVAudioSessionCategoryOptions.mixWithOthers,
      avAudioSessionMode: AVAudioSessionMode.voiceChat,
      avAudioSessionRouteSharingPolicy: AVAudioSessionRouteSharingPolicy.defaultPolicy,
      avAudioSessionSetActiveOptions: AVAudioSessionSetActiveOptions.none,
      androidAudioAttributes: const AndroidAudioAttributes(
        contentType: AndroidAudioContentType.music,
        flags: AndroidAudioFlags.none,
        usage: AndroidAudioUsage.media,
      ),
      androidAudioFocusGainType: AndroidAudioFocusGainType.gainTransientMayDuck,
      androidWillPauseWhenDucked: false,
    ));

    // Monitorear cuando el SO intenta interrumpir el audio
    _interruptionSub = session.interruptionEventStream.listen((event) {
      print('[AudioEngine] Interruption event: begin=${event.begin}, type=${event.type}');
      if (!event.begin && !_isIntentionalStop) {
        _checkAndRestartCapture();
      }
    });

    await _captureMethod.invokeMethod('initPlayer');
    _isEngineReady = true;
  }

  // Inicia la captura usando nuestro plugin nativo (AudioCapturePlugin.java).
  // Este plugin NO solicita foco de audio, por lo que no pausa Spotify/YouTube.
  Future<void> startCapture() async {
    _isIntentionalStop = false;
    _isRestarting = false;
    
    if (!_isEngineReady) {
      await initializeEngine();
    }
    
    // Cancelar suscripcion anterior si existe
    await _nativeAudioSub?.cancel();
    
    // Detener captura nativa anterior
    try { await _captureMethod.invokeMethod('stop'); } catch (_) {}
    
    try {
      // Iniciar captura nativa. El plugin maneja AEC segun el modo.
      await _captureMethod.invokeMethod('start', {
        'shareAudio': shareAudioNotifier.value,
      });
      
      // Reiniciar el heartbeat
      _lastMicDataTime = DateTime.now();
      _startHeartbeat();
      micStatusNotifier.value = MicStatus.active;

      // Escuchar el stream de PCM desde el EventChannel nativo
      _nativeAudioSub = _captureStream.receiveBroadcastStream().listen((data) {
        // data llega como byte[] desde Java (List<int> en Dart)
        final Uint8List pcmData = data is Uint8List ? data : Uint8List.fromList(List<int>.from(data));
        
        // Actualizar heartbeat con cada chunk recibido
        _lastMicDataTime = DateTime.now();
        if (micStatusNotifier.value != MicStatus.active) {
          micStatusNotifier.value = MicStatus.active;
        }
        
        if (_isVoiceActive(pcmData)) {
          _microphoneController.add(List<int>.from(pcmData));
        }
      }, onError: (error) {
        print('[AudioEngine] Error en stream nativo de microfono: $error');
        _onMicLost();
      }, onDone: () {
        print('[AudioEngine] Stream nativo de microfono finalizado.');
        _onMicLost();
      });
    } catch (e) {
      print('[AudioEngine] Error al iniciar captura nativa: $e');
      _onMicLost();
    }
  }

  // Timer periodico que verifica si el microfono sigue enviando datos.
  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(_heartbeatInterval, (_) {
      if (_isIntentionalStop) return;
      final silenceDuration = DateTime.now().difference(_lastMicDataTime);
      if (silenceDuration > _micSilenceThreshold) {
        print('[AudioEngine] Heartbeat: Sin datos del microfono por ${silenceDuration.inSeconds}s. Forzando reconexion.');
        _onMicLost();
      }
    });
  }

  // Punto central cuando se detecta que el microfono cayo
  void _onMicLost() {
    if (_isIntentionalStop) return;
    micStatusNotifier.value = MicStatus.lost;
    _checkAndRestartCapture();
  }

  // Mecanismo de resiliencia: reconexion automatica
  void _checkAndRestartCapture() {
    if (_isIntentionalStop || _isRestarting) return;
    _isRestarting = true;
    micStatusNotifier.value = MicStatus.reconnecting;
    
    print('[AudioEngine] Intentando reconectar microfono en 2 segundos...');
    Future.delayed(const Duration(seconds: 2), () {
      if (!_isIntentionalStop) {
        print('[AudioEngine] Reconectando...');
        startCapture();
      }
    });
  }

  // Detiene la captura explicitamente
  Future<void> stopCapture() async {
    _isIntentionalStop = true;
    _isRestarting = false;
    _heartbeatTimer?.cancel();
    await _nativeAudioSub?.cancel();
    try { await _captureMethod.invokeMethod('stop'); } catch (_) {}
  }

  // Reproduce el buffer de audio recibido.
  Future<void> playOpusAudio(List<int> audioBytes) async {
    List<int> scaledBytes = audioBytes;
    if (_intercomVolume != 1.0) {
      scaledBytes = List<int>.filled(audioBytes.length, 0);
      for (int i = 0; i < audioBytes.length - 1; i += 2) {
        int sample = audioBytes[i] | (audioBytes[i + 1] << 8);
        if (sample > 32767) sample -= 65536;
        
        sample = (sample * _intercomVolume).round();
        if (sample > 32767) sample = 32767;
        if (sample < -32768) sample = -32768;
        
        scaledBytes[i] = sample & 0xFF;
        scaledBytes[i + 1] = (sample >> 8) & 0xFF;
      }
    }
    
    final pcmData = Uint8List.fromList(scaledBytes);
    try {
      await _captureMethod.invokeMethod('playChunk', {'pcmData': pcmData});
    } catch (e) {
      print('[AudioEngine] Error reproduciendo chunk de audio: $e');
    }
  }

  bool _isVoiceActive(Uint8List pcmData) {
    if (pcmData.isEmpty) return false;
    double sum = 0.0;
    
    for (int i = 0; i < pcmData.length - 1; i += 2) {
      int sample = pcmData[i] | (pcmData[i + 1] << 8);
      if (sample > 32767) sample -= 65536;
      sum += (sample * sample);
    }
    
    double rms = sqrt(sum / (pcmData.length / 2));
    return rms > _vadThreshold;
  }

  void dispose() {
    _isIntentionalStop = true;
    _heartbeatTimer?.cancel();
    stopCapture();
    try { _captureMethod.invokeMethod('stopPlayer'); } catch (_) {}
    _interruptionSub?.cancel();
    _microphoneController.close();
    micStatusNotifier.dispose();
    shareAudioNotifier.dispose();
  }
}
