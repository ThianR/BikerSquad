import 'dart:async';
import 'package:flutter/services.dart';

// Motor de Audio y Wrapper Nativo
// Utiliza MethodChannels para comunicarse con el codigo Nativo el cual 
// maneja Opus, VAD y AEC (Cumple con Tareas 6 y 7).
class AudioEngine {
  static const MethodChannel _audioChannel = MethodChannel('com.bike.squad/audio');
  static const EventChannel _audioStream = EventChannel('com.bike.squad/audio_stream');

  // Stream para exponer audio de micrófono que ya pasó el filtro VAD y fue comprimido en Opus.
  final StreamController<List<int>> _microphoneController = StreamController<List<int>>.broadcast();
  Stream<List<int>> get encodedAudioStream => _microphoneController.stream;

  StreamSubscription _nativeStreamSub;

  // Inicializa el hardware
  Future<void> initializeEngine() async {
    await _audioChannel.invokeMethod('initAudioEngine');
  }

  // Inicia la captura. Al estar el VAD en nativo, el stream solo generará 
  // eventos cuando realmente el usuario esté hablando (Ahorro de red).
  Future<void> startCapture() async {
    await _audioChannel.invokeMethod('startCapture');
    
    _nativeStreamSub = _audioStream.receiveBroadcastStream().listen((data) {
      // Data es un buffer PCM comprimido a Opus en código nativo (Kotlin/Swift)
      if (data is List<int> || (data != null && data.length > 0)) {
        _microphoneController.add(List<int>.from(data));
      }
    });
  }

  // Detiene la captura explícitamente
  Future<void> stopCapture() async {
    await _audioChannel.invokeMethod('stopCapture');
    if (_nativeStreamSub != null) {
      await _nativeStreamSub.cancel();
    }
  }

  // Envía el stream opus recibido nuevamente al nativo para ser procesado/reproducido 
  // por el motor interno del sistema operativo.
  Future<void> playOpusAudio(List<int> opusBytes) async {
    await _audioChannel.invokeMethod('playAudio', {'data': opusBytes});
  }

  void dispose() {
    stopCapture();
    _microphoneController.close();
  }
}
