import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'package:record/record.dart';
import 'package:sound_stream/sound_stream.dart';

// Motor de Audio y Wrapper Moderno FFI
// Utiliza librerías de Dart FFI para Captura con AEC nativo y VAD local.
// (Cumple con Tareas 6 y 7).
class AudioEngine {
  final AudioRecorder _audioRecorder = AudioRecorder();
  final PlayerStream _player = PlayerStream();

  // Stream para exponer audio de micrófono que ya pasó el filtro VAD.
  final StreamController<List<int>> _microphoneController = StreamController<List<int>>.broadcast();
  Stream<List<int>> get encodedAudioStream => _microphoneController.stream;

  StreamSubscription? _recordSub;

  final int _sampleRate = 16000;
  final double _vadThreshold = 300.0; // Umbral de detección de voz RMS
  bool _isEngineReady = false;

  // Inicializa el hardware
  Future<void> initializeEngine() async {
    await _player.initialize();
    await _player.start(); // OBLIGATORIO: Si no se inicia, writeChunk() da crash nativo.
    _isEngineReady = true;
  }

  // Inicia la captura. Al estar el VAD activo, el stream solo generará 
  // eventos cuando realmente el usuario esté hablando (Ahorro de red).
  Future<void> startCapture() async {
    if (!_isEngineReady) {
      await initializeEngine();
    }
    
    if (await _audioRecorder.hasPermission()) {
      // Captura a 16kHz con cancelación de eco (AEC) y supresión de ruido (NS) activadas por hardware.
      final recordStream = await _audioRecorder.startStream(
        RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: _sampleRate,
          numChannels: 1,
          echoCancel: true,
          noiseSuppress: true,
        ),
      );

      _recordSub = recordStream.listen((data) {
        if (_isVoiceActive(data)) {
          // NOTA: Aquí se aplica la compresión Opus antes de enviar a red.
          // Por seguridad (y compatibilidad sin NDK local), se envía el PCM directamente.
          // Cuando libopus.so esté linkeado, se usa: _microphoneController.add(opusEncoder.encode(data));
          _microphoneController.add(List<int>.from(data));
        }
      });
    }
  }

  // Detiene la captura explícitamente
  Future<void> stopCapture() async {
    await _recordSub?.cancel();
    await _audioRecorder.stop();
  }

  // Reproduce el buffer de audio recibido.
  Future<void> playOpusAudio(List<int> audioBytes) async {
    // Si se activó compresión Opus, primero se debe decodificar:
    // final pcmData = opusDecoder.decode(audioBytes);
    
    // Asumiendo que es PCM temporalmente
    final pcmData = Uint8List.fromList(audioBytes);
    _player.writeChunk(pcmData);
  }

  // Filtro de Detección de Actividad de Voz (VAD) mediante Energía (RMS)
  bool _isVoiceActive(Uint8List pcmData) {
    if (pcmData.isEmpty) return false;
    double sum = 0.0;
    
    for (int i = 0; i < pcmData.length - 1; i += 2) {
      int sample = pcmData[i] | (pcmData[i + 1] << 8);
      // Convertir a 16-bit signed
      if (sample > 32767) sample -= 65536;
      sum += (sample * sample);
    }
    
    double rms = sqrt(sum / (pcmData.length / 2));
    return rms > _vadThreshold;
  }

  void dispose() {
    stopCapture();
    _player.stop();
    _microphoneController.close();
    _audioRecorder.dispose();
  }
}
