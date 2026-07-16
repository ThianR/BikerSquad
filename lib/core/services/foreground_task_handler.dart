import 'package:flutter_foreground_task/flutter_foreground_task.dart';

@pragma('vm:entry-point')
void startCallback() {
  FlutterForegroundTask.setTaskHandler(SwarmTaskHandler());
}

class SwarmTaskHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    print('Foreground Service Started: ${starter.name}');
  }

  @override
  void onRepeatEvent(DateTime timestamp) {
    // Keep alive. El motor de audio y la red corren en el main isolate,
    // así que este callback solo sirve para mantener el servicio activo.
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    print('Foreground Service Destroyed (isTimeout: $isTimeout)');
  }

  @override
  void onReceiveData(Object data) {
    // No es necesario en este flujo.
  }

  @override
  void onNotificationButtonPressed(String id) {
    if (id == 'btn_mute') {
      FlutterForegroundTask.sendDataToMain('toggle_mute');
    } else if (id == 'btn_disconnect') {
      FlutterForegroundTask.sendDataToMain('disconnect');
    }
  }

  @override
  void onNotificationPressed() {
    FlutterForegroundTask.launchApp();
  }

  @override
  void onNotificationDismissed() {
    print('Notification dismissed');
  }
}
