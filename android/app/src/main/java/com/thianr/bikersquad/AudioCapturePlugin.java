package com.thianr.bikersquad;

import android.content.Context;
import android.media.AudioDeviceInfo;
import android.media.AudioFormat;
import android.media.AudioManager;
import android.media.AudioRecord;
import android.media.MediaRecorder;
import android.media.audiofx.AcousticEchoCanceler;
import android.media.audiofx.NoiseSuppressor;
import android.media.AudioAttributes;
import android.media.AudioTrack;
import android.content.BroadcastReceiver;
import android.content.Intent;
import android.content.IntentFilter;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import androidx.annotation.NonNull;

import java.io.File;
import java.io.FileOutputStream;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ConcurrentLinkedQueue;

import io.github.jaredmdobson.OpusEncoder;
import io.github.jaredmdobson.OpusDecoder;
import io.github.jaredmdobson.OpusApplication;
import io.github.jaredmdobson.OpusException;

import io.flutter.plugin.common.EventChannel;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.embedding.engine.FlutterEngine;

public class AudioCapturePlugin {

    private static final String TAG = "AudioCapturePlugin";
    private static final String METHOD_CHANNEL = "com.thianr.bikersquad/audio_capture";
    private static final String EVENT_CHANNEL  = "com.thianr.bikersquad/audio_capture_stream";

    private AudioRecord audioRecord;
    private AcousticEchoCanceler echoCanceler;
    private NoiseSuppressor noiseSuppressor;
    private Thread captureThread;
    private volatile boolean isCapturing = false;
    private EventChannel.EventSink eventSink;
    private final Handler mainHandler = new Handler(Looper.getMainLooper());

    private AudioManager audioManager;
    private Context pluginContext;
    private BroadcastReceiver scoReceiver;
    private FileOutputStream audioDumpStream;
    private AudioTrack audioTrack;
    private ExecutorService playExecutor;

    private static final int SAMPLE_RATE = 16000;
    private static final int CHANNEL_CONFIG = AudioFormat.CHANNEL_IN_MONO;
    private static final int AUDIO_FORMAT = AudioFormat.ENCODING_PCM_16BIT;
    
    private boolean shareAudio = false;

    // Opus & JitterMixer
    private OpusEncoder opusEncoder;
    private static final int OPUS_FRAME_SIZE = 320; // 20ms @ 16kHz
    private final ConcurrentHashMap<Byte, ConcurrentLinkedQueue<byte[]>> jitterBuffers = new ConcurrentHashMap<>();
    private final ConcurrentHashMap<Byte, OpusDecoder> opusDecoders = new ConcurrentHashMap<>();
    private volatile boolean isMixerRunning = false;
    private Thread mixerThread;
    public void register(@NonNull FlutterEngine flutterEngine, Context context) {
        this.pluginContext = context;
        this.audioManager = (AudioManager) context.getSystemService(Context.AUDIO_SERVICE);

        new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), METHOD_CHANNEL)
            .setMethodCallHandler((call, result) -> {
                switch (call.method) {
                    case "start":
                        Boolean share = call.argument("shareAudio");
                        if (share != null) {
                            shareAudio = share;
                        }
                        startCapture();
                        result.success(true);
                        break;
                    case "stop":
                        stopCapture();
                        result.success(true);
                        break;
                    case "initPlayer":
                        initPlayer();
                        result.success(true);
                        break;
                    case "playChunk":
                        byte[] opusData = call.argument("opusData");
                        Integer senderId = call.argument("senderId");
                        if (opusData != null && senderId != null) {
                            queueOpusPacket(senderId.byteValue(), opusData);
                        }
                        result.success(true);
                        break;
                    case "stopPlayer":
                        stopPlayer();
                        result.success(true);
                        break;
                    case "setVolume":
                        Double volume = call.argument("volume");
                        if (volume != null) {
                            if (audioTrack != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                                audioTrack.setVolume(volume.floatValue());
                            }
                        }
                        result.success(true);
                        break;
                    default:
                        result.notImplemented();
                }
            });

        new EventChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), EVENT_CHANNEL)
            .setStreamHandler(new EventChannel.StreamHandler() {
                @Override
                public void onListen(Object arguments, EventChannel.EventSink events) {
                    eventSink = events;
                }
                @Override
                public void onCancel(Object arguments) {
                    eventSink = null;
                    stopCapture();
                }
            });
    }

    private void startCapture() {
        if (isCapturing) return;

        if (audioManager != null) {
            // Registrar receiver para SCO asincrono
            scoReceiver = new BroadcastReceiver() {
                @Override
                public void onReceive(Context context, Intent intent) {
                    int state = intent.getIntExtra(AudioManager.EXTRA_SCO_AUDIO_STATE, AudioManager.SCO_AUDIO_STATE_ERROR);
                    Log.d(TAG, "SCO State cambiado: " + state);
                    if (state == AudioManager.SCO_AUDIO_STATE_CONNECTED) {
                        Log.d(TAG, "SCO conectado exitosamente. Iniciando captura interna.");
                        if (pluginContext != null) {
                            try { pluginContext.unregisterReceiver(this); } catch (Exception e) {}
                        }
                        scoReceiver = null;
                        startInternalCapture();
                    }
                }
            };
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    pluginContext.registerReceiver(scoReceiver, new IntentFilter(AudioManager.ACTION_SCO_AUDIO_STATE_UPDATED), Context.RECEIVER_EXPORTED);
                } else {
                    pluginContext.registerReceiver(scoReceiver, new IntentFilter(AudioManager.ACTION_SCO_AUDIO_STATE_UPDATED));
                }
            } catch (Exception e) {
                Log.e(TAG, "Error registrando scoReceiver", e);
            }

            Log.d(TAG, "Solicitando inicio de SCO de forma asincrona...");
            audioManager.setMode(AudioManager.MODE_IN_COMMUNICATION);
            audioManager.startBluetoothSco();
            audioManager.setBluetoothScoOn(true);
            
            // Timeout de seguridad en caso de que el Broadcast nunca llegue
            mainHandler.postDelayed(() -> {
                if (scoReceiver != null) {
                    Log.e(TAG, "Timeout esperando conexion SCO. Forzando inicio de captura.");
                    if (pluginContext != null) {
                        try { pluginContext.unregisterReceiver(scoReceiver); } catch (Exception e) {}
                    }
                    scoReceiver = null;
                    startInternalCapture();
                }
            }, 3000);
        } else {
            startInternalCapture();
        }
    }

    private void startInternalCapture() {
        if (isCapturing) return; // Evitar multiples inicios

        int bufferSize = AudioRecord.getMinBufferSize(SAMPLE_RATE, CHANNEL_CONFIG, AUDIO_FORMAT);
        if (bufferSize == AudioRecord.ERROR || bufferSize == AudioRecord.ERROR_BAD_VALUE) {
            bufferSize = SAMPLE_RATE * 2;
        }

        // Usamos AudioSource.MIC siempre con setPreferredDevice(btMic) para evitar que
        // Samsung HAL mutee VOICE_COMMUNICATION cuando la Zona Wi-Fi (Hotspot) esta activa.
        int audioSource = MediaRecorder.AudioSource.MIC;

        try {
            // Buscar dispositivos Bluetooth de entrada (microfono) y salida (altavoz)
            AudioDeviceInfo btMic = null;
            AudioDeviceInfo btSpeaker = null;

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && audioManager != null) {
                // Dispositivos de entrada
                AudioDeviceInfo[] inputDevices = audioManager.getDevices(AudioManager.GET_DEVICES_INPUTS);
                Log.d(TAG, "Dispositivos de entrada disponibles:");
                for (AudioDeviceInfo info : inputDevices) {
                    CharSequence productName = info.getProductName() != null ? info.getProductName() : "Unknown";
                    Log.d(TAG, "  IN: " + productName + " (Tipo: " + info.getType() + ")");
                    if (btMic == null && (
                        info.getType() == AudioDeviceInfo.TYPE_BLUETOOTH_SCO || 
                        info.getType() == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                        info.getType() == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
                        info.getType() == AudioDeviceInfo.TYPE_USB_HEADSET)) {
                        btMic = info;
                    }
                }

                // Dispositivos de salida
                AudioDeviceInfo[] outputDevices = audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS);
                Log.d(TAG, "Dispositivos de salida disponibles:");
                for (AudioDeviceInfo info : outputDevices) {
                    CharSequence productName = info.getProductName() != null ? info.getProductName() : "Unknown";
                    Log.d(TAG, "  OUT: " + productName + " (Tipo: " + info.getType() + ")");
                    if (btSpeaker == null && (
                        info.getType() == AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
                        info.getType() == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                        info.getType() == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
                        info.getType() == AudioDeviceInfo.TYPE_USB_HEADSET)) {
                        btSpeaker = info;
                    }
                }
            }

            // --- Configurar AudioRecord (captura / microfono) ---
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                audioRecord = new AudioRecord.Builder()
                        .setAudioSource(audioSource)
                        .setAudioFormat(new AudioFormat.Builder()
                                .setEncoding(AUDIO_FORMAT)
                                .setSampleRate(SAMPLE_RATE)
                                .setChannelMask(CHANNEL_CONFIG)
                                .build())
                        .setBufferSizeInBytes(bufferSize)
                        .build();

                if (btMic != null) {
                    boolean success = audioRecord.setPreferredDevice(btMic);
                    CharSequence pn = btMic.getProductName() != null ? btMic.getProductName() : "Unknown";
                    Log.d(TAG, "AudioRecord -> setPreferredDevice: " + pn + " (Tipo " + btMic.getType() + "): " + success);
                } else {
                    Log.d(TAG, "No se encontro mic BT, usando microfono interno");
                }
            } else {
                audioRecord = new AudioRecord(
                    audioSource, SAMPLE_RATE, CHANNEL_CONFIG, AUDIO_FORMAT, bufferSize);
            }

            if (audioRecord.getState() != AudioRecord.STATE_INITIALIZED) {
                Log.e(TAG, "AudioRecord no se pudo inicializar");
                audioRecord.release();
                audioRecord = null;
                return;
            }

            try {
                opusEncoder = new OpusEncoder(SAMPLE_RATE, 1, OpusApplication.OPUS_APPLICATION_VOIP);
            } catch (OpusException e) {
                Log.e(TAG, "Error inicializando OpusEncoder", e);
            }

            // --- Configurar AudioTrack (reproduccion / altavoz del casco) ---
            initPlayerInternal(btSpeaker);

            int sessionId = audioRecord.getAudioSessionId();
            releaseAudioEffects();

            if (!shareAudio) {
                if (AcousticEchoCanceler.isAvailable()) {
                    echoCanceler = AcousticEchoCanceler.create(sessionId);
                    if (echoCanceler != null) echoCanceler.setEnabled(true);
                }
                if (NoiseSuppressor.isAvailable()) {
                    noiseSuppressor = NoiseSuppressor.create(sessionId);
                    if (noiseSuppressor != null) noiseSuppressor.setEnabled(true);
                }
            }

            // Volcado de audio de depuracion
            try {
                String timestamp = new SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(new Date());
                File dumpFile = new File(pluginContext.getExternalFilesDir(null), "DEBUG_audio_" + timestamp + ".pcm");
                audioDumpStream = new FileOutputStream(dumpFile);
                Log.d(TAG, "Volcando audio en: " + dumpFile.getAbsolutePath());
            } catch (Exception e) {
                Log.e(TAG, "Error al crear archivo de dump PCM", e);
            }

            isCapturing = true;
            audioRecord.startRecording();

            captureThread = new Thread(() -> {
                short[] shortBuffer = new short[OPUS_FRAME_SIZE];
                byte[] encodedBuffer = new byte[1275]; // Max Opus packet size
                while (isCapturing) {
                    int shortsRead = audioRecord.read(shortBuffer, 0, shortBuffer.length, AudioRecord.READ_BLOCKING);
                    if (shortsRead > 0) {
                        // VAD
                        double sum = 0.0;
                        for (int i = 0; i < shortsRead; i++) {
                            sum += (shortBuffer[i] * shortBuffer[i]);
                        }
                        double rms = Math.sqrt(sum / shortsRead);
                        
                        if (rms > 80.0) { // Umbral VAD
                            int encodedLength = 0;
                            if (opusEncoder != null) {
                                try {
                                    encodedLength = opusEncoder.encode(shortBuffer, 0, OPUS_FRAME_SIZE, encodedBuffer, 0, encodedBuffer.length);
                                } catch (OpusException e) {
                                    Log.e(TAG, "Error codificando Opus", e);
                                }
                            }
                            
                            if (encodedLength > 0 && eventSink != null) {
                                byte[] chunk = new byte[encodedLength];
                                System.arraycopy(encodedBuffer, 0, chunk, 0, encodedLength);
                                mainHandler.post(() -> {
                                    if (eventSink != null) eventSink.success(chunk);
                                });
                            }
                        }
                    }
                }
                
                // Cerrar stream de dump al terminar
                if (audioDumpStream != null) {
                    try {
                        audioDumpStream.close();
                        audioDumpStream = null;
                    } catch (Exception e) {}
                }
            }, "AudioCaptureThread");
            captureThread.setPriority(Thread.MAX_PRIORITY);
            captureThread.start();

        } catch (SecurityException e) {
            Log.e(TAG, "Permiso RECORD_AUDIO no concedido", e);
        }
    }

    private void releaseAudioEffects() {
        if (echoCanceler != null) {
            echoCanceler.setEnabled(false);
            echoCanceler.release();
            echoCanceler = null;
        }
        if (noiseSuppressor != null) {
            noiseSuppressor.setEnabled(false);
            noiseSuppressor.release();
            noiseSuppressor = null;
        }
    }

    private void initPlayer() {
        // Solo preparar el executor. El AudioTrack se crea en startInternalCapture
        // cuando ya tenemos el dispositivo BT identificado.
        if (playExecutor == null) {
            playExecutor = Executors.newSingleThreadExecutor();
        }
        Log.d(TAG, "Player executor preparado.");
    }

    // Crea el AudioTrack y lo enruta al dispositivo BT de salida si existe.
    // Se llama desde startInternalCapture() cuando SCO ya esta activo.
    private void initPlayerInternal(AudioDeviceInfo btSpeaker) {
        stopPlayer(); // Liberar AudioTrack anterior si existe

        if (playExecutor == null) {
            playExecutor = Executors.newSingleThreadExecutor();
        }

        int bufferSize = AudioTrack.getMinBufferSize(SAMPLE_RATE, AudioFormat.CHANNEL_OUT_MONO, AUDIO_FORMAT);
        if (bufferSize == AudioTrack.ERROR || bufferSize == AudioTrack.ERROR_BAD_VALUE) {
            bufferSize = SAMPLE_RATE * 2;
        }

        // USAGE_MEDIA en lugar de USAGE_VOICE_COMMUNICATION para evitar que Android
        // mantenga MODE_IN_COMMUNICATION activo despues de cerrar la sesion, lo cual
        // enruta todo el audio del sistema al parlante de llamada (earpiece).
        // El ruteo al dispositivo BT se gestiona explicitamente con setPreferredDevice.
        AudioAttributes.Builder attributesBuilder = new AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH);
                
        AudioFormat.Builder formatBuilder = new AudioFormat.Builder()
                .setEncoding(AUDIO_FORMAT)
                .setSampleRate(SAMPLE_RATE)
                .setChannelMask(AudioFormat.CHANNEL_OUT_MONO);

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            audioTrack = new AudioTrack.Builder()
                    .setAudioAttributes(attributesBuilder.build())
                    .setAudioFormat(formatBuilder.build())
                    .setBufferSizeInBytes(bufferSize)
                    .setTransferMode(AudioTrack.MODE_STREAM)
                    .build();

            if (btSpeaker != null) {
                boolean success = audioTrack.setPreferredDevice(btSpeaker);
                CharSequence pn = btSpeaker.getProductName() != null ? btSpeaker.getProductName() : "Unknown";
                Log.d(TAG, "AudioTrack -> setPreferredDevice: " + pn + " (Tipo " + btSpeaker.getType() + "): " + success);
            } else {
                Log.d(TAG, "No se encontro altavoz BT, audio saldra por altavoz del telefono");
            }
        } else {
            audioTrack = new AudioTrack(
                    AudioManager.STREAM_VOICE_CALL,
                    SAMPLE_RATE,
                    AudioFormat.CHANNEL_OUT_MONO,
                    AUDIO_FORMAT,
                    bufferSize,
                    AudioTrack.MODE_STREAM
            );
        }

        if (audioTrack.getState() == AudioTrack.STATE_INITIALIZED) {
            audioTrack.play();
            startJitterMixer();
            Log.d(TAG, "AudioTrack y JitterMixer iniciados correctamente.");
        } else {
            Log.e(TAG, "Error inicializando AudioTrack");
            audioTrack.release();
            audioTrack = null;
        }
    }

    private void queueOpusPacket(byte senderId, byte[] opusData) {
        if (!jitterBuffers.containsKey(senderId)) {
            jitterBuffers.put(senderId, new ConcurrentLinkedQueue<>());
        }
        ConcurrentLinkedQueue<byte[]> queue = jitterBuffers.get(senderId);
        if (queue != null) {
            // Limitar el buffer a 5 frames (100ms) para evitar latencia excesiva
            if (queue.size() > 5) {
                queue.poll();
            }
            queue.offer(opusData);
        }
    }

    private void startJitterMixer() {
        if (isMixerRunning) return;
        isMixerRunning = true;
        
        mixerThread = new Thread(() -> {
            short[] mixedPcm = new short[OPUS_FRAME_SIZE];
            byte[] outBytes = new byte[OPUS_FRAME_SIZE * 2];
            
            while (isMixerRunning) {
                boolean hasAudio = false;
                for (int i = 0; i < OPUS_FRAME_SIZE; i++) mixedPcm[i] = 0;
                
                for (Byte senderId : jitterBuffers.keySet()) {
                    ConcurrentLinkedQueue<byte[]> queue = jitterBuffers.get(senderId);
                    OpusDecoder decoder = opusDecoders.get(senderId);
                    
                    if (decoder == null) {
                        try {
                            decoder = new OpusDecoder(SAMPLE_RATE, 1);
                            opusDecoders.put(senderId, decoder);
                        } catch (OpusException e) {
                            Log.e(TAG, "Error inicializando OpusDecoder", e);
                            continue;
                        }
                    }
                    
                    byte[] opusPayload = (queue != null) ? queue.poll() : null;
                    short[] decodedPcm = new short[OPUS_FRAME_SIZE];
                    
                    try {
                        if (opusPayload != null && opusPayload.length > 0) {
                            decoder.decode(opusPayload, 0, opusPayload.length, decodedPcm, 0, OPUS_FRAME_SIZE, false);
                            hasAudio = true;
                        } else {
                            // Packet Loss Concealment (PLC)
                            decoder.decode(null, 0, 0, decodedPcm, 0, OPUS_FRAME_SIZE, false);
                        }
                    } catch (OpusException e) {
                        Log.e(TAG, "Opus decode error", e);
                    }
                    
                    // Mezcla PCM con Soft-Clipping (Clamping)
                    for (int i = 0; i < OPUS_FRAME_SIZE; i++) {
                        int sum = mixedPcm[i] + decodedPcm[i];
                        if (sum > 32767) sum = 32767;
                        else if (sum < -32768) sum = -32768;
                        mixedPcm[i] = (short) sum;
                    }
                }
                
                if (hasAudio && audioTrack != null && audioTrack.getPlayState() == AudioTrack.PLAYSTATE_PLAYING) {
                    for (int i = 0; i < OPUS_FRAME_SIZE; i++) {
                        outBytes[i * 2] = (byte) (mixedPcm[i] & 0xFF);
                        outBytes[i * 2 + 1] = (byte) ((mixedPcm[i] >> 8) & 0xFF);
                    }
                    audioTrack.write(outBytes, 0, outBytes.length);
                } else {
                    try { Thread.sleep(20); } catch (InterruptedException ignored) {}
                }
            }
        }, "JitterMixerThread");
        mixerThread.setPriority(Thread.MAX_PRIORITY);
        mixerThread.start();
    }

    private void stopPlayer() {
        if (playExecutor != null) {
            playExecutor.shutdownNow();
            playExecutor = null;
        }
        
        isMixerRunning = false;
        if (mixerThread != null) {
            try { mixerThread.join(1000); } catch (InterruptedException ignored) {}
            mixerThread = null;
        }

        if (audioTrack != null) {
            try {
                if (audioTrack.getPlayState() == AudioTrack.PLAYSTATE_PLAYING) {
                    audioTrack.stop();
                }
                audioTrack.release();
            } catch (Exception e) {
                Log.e(TAG, "Error deteniendo AudioTrack", e);
            }
            audioTrack = null;
        }

        // Restaurar el modo de audio del sistema
        if (audioManager != null) {
            audioManager.setBluetoothScoOn(false);
            audioManager.stopBluetoothSco();
            audioManager.setMode(AudioManager.MODE_NORMAL);
            Log.d(TAG, "stopPlayer: modo de audio restaurado a MODE_NORMAL.");
        }
    }

    private void stopCapture() {
        isCapturing = false;

        if (scoReceiver != null && pluginContext != null) {
            try { pluginContext.unregisterReceiver(scoReceiver); } catch (Exception e) {}
            scoReceiver = null;
        }

        if (captureThread != null) {
            try { captureThread.join(1000); } catch (InterruptedException ignored) {}
            captureThread = null;
        }

        releaseAudioEffects();

        if (audioRecord != null) {
            try { audioRecord.stop(); } catch (IllegalStateException ignored) {}
            audioRecord.release();
            audioRecord = null;
        }
        
        if (audioManager != null) {
            audioManager.setBluetoothScoOn(false);
            audioManager.stopBluetoothSco();
            audioManager.setMode(AudioManager.MODE_NORMAL);
        }
    }
}
