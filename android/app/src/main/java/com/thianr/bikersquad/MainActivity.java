package com.thianr.bikersquad;

import android.content.Context;
import android.net.wifi.WifiManager;
import androidx.annotation.NonNull;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;

public class MainActivity extends FlutterActivity {
    private static final String CHANNEL = "com.thianr.bikersquad/multicast";
    private WifiManager.MulticastLock multicastLock;
    private final AudioCapturePlugin audioCapturePlugin = new AudioCapturePlugin();

    @Override
    public void configureFlutterEngine(@NonNull FlutterEngine flutterEngine) {
        super.configureFlutterEngine(flutterEngine);
        
        // Registrar plugin de captura de audio nativo
        audioCapturePlugin.register(flutterEngine, getApplicationContext());
        
        new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), CHANNEL)
                .setMethodCallHandler(
                    (call, result) -> {
                        if (call.method.equals("acquire")) {
                            if (multicastLock == null) {
                                WifiManager wifi = (WifiManager) getApplicationContext().getSystemService(Context.WIFI_SERVICE);
                                if (wifi != null) {
                                    multicastLock = wifi.createMulticastLock("bikerSquadMulticastLock");
                                    multicastLock.setReferenceCounted(true);
                                }
                            }
                            if (multicastLock != null && !multicastLock.isHeld()) {
                                multicastLock.acquire();
                            }
                            result.success(true);
                        } else if (call.method.equals("release")) {
                            if (multicastLock != null && multicastLock.isHeld()) {
                                multicastLock.release();
                            }
                            result.success(true);
                        } else {
                            result.notImplemented();
                        }
                    }
                );
    }
}
