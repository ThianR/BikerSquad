package com.thianr.bikersquad;

import android.content.Context;
import android.media.AudioFormat;
import android.media.AudioManager;
import android.media.AudioRecord;
import android.media.MediaRecorder;
import android.media.audiofx.AcousticEchoCanceler;
import android.media.audiofx.NoiseSuppressor;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import androidx.annotation.NonNull;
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

    private static final int SAMPLE_RATE = 16000;
    private static final int CHANNEL_CONFIG = AudioFormat.CHANNEL_IN_MONO;
    private static final int AUDIO_FORMAT = AudioFormat.ENCODING_PCM_16BIT;
    
    private boolean shareAudio = false;

    public void register(@NonNull FlutterEngine flutterEngine, Context context) {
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

    private void configureAudioRouting() {
        if (audioManager == null) return;
        
        // ELIMINAMOS TODOS los setSpeakerphoneOn y setMode.
        // Forzar esos valores es lo que causa que Android se confunda 
        // y mande el audio al altavoz o al auricular pequeno.
        
        // Simplemente solicitamos iniciar el canal Bluetooth SCO (para capturar 
        // el microfono del casco si lo hay). Si no hay casco, el SO lo ignora.
        audioManager.startBluetoothSco();
        audioManager.setBluetoothScoOn(true);
    }

    private void startCapture() {
        if (isCapturing) return;

        int bufferSize = AudioRecord.getMinBufferSize(SAMPLE_RATE, CHANNEL_CONFIG, AUDIO_FORMAT);
        if (bufferSize == AudioRecord.ERROR || bufferSize == AudioRecord.ERROR_BAD_VALUE) {
            bufferSize = SAMPLE_RATE * 2;
        }

        configureAudioRouting();

        // Si shareAudio es falso (Solo mi voz), intentamos usar VOICE_COMMUNICATION para mejor reduccion de ruido nativa.
        // Si es verdadero (Compartiendo audio), usamos MIC para evitar politicas estrictas del SO que pausan musica.
        int audioSource = !shareAudio ? MediaRecorder.AudioSource.VOICE_COMMUNICATION : MediaRecorder.AudioSource.MIC;

        try {
            audioRecord = new AudioRecord(
                audioSource,
                SAMPLE_RATE,
                CHANNEL_CONFIG,
                AUDIO_FORMAT,
                bufferSize
            );

            if (audioRecord.getState() != AudioRecord.STATE_INITIALIZED) {
                Log.e(TAG, "AudioRecord no se pudo inicializar");
                audioRecord.release();
                audioRecord = null;
                return;
            }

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

            isCapturing = true;
            audioRecord.startRecording();

            captureThread = new Thread(() -> {
                byte[] buffer = new byte[640];
                while (isCapturing) {
                    int bytesRead = audioRecord.read(buffer, 0, buffer.length);
                    if (bytesRead > 0 && eventSink != null) {
                        byte[] chunk = new byte[bytesRead];
                        System.arraycopy(buffer, 0, chunk, 0, bytesRead);
                        mainHandler.post(() -> {
                            if (eventSink != null) eventSink.success(chunk);
                        });
                    }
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

    private void stopCapture() {
        isCapturing = false;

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
        }
    }
}
