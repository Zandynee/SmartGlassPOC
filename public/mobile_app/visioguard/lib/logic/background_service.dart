// Keeps VisioGuard running while the app is in the background / screen is off.
//
// Android kills background apps (BLE link, 500 ms database writes, alert timers)
// unless a *foreground service* is running. This starts one — with the usual
// persistent notification — while the app is live (BLE connected or simulating)
// and stops it again when monitoring ends.
//
// The sensor logic stays in the main isolate (SensorsController); the service
// only keeps the process and a CPU wake-lock alive, so its task handler is empty.
// Needs the AndroidManifest entries listed in the README / chat notes.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

@pragma('vm:entry-point')
void backgroundStartCallback() {
  FlutterForegroundTask.setTaskHandler(_KeepAliveHandler());
}

class _KeepAliveHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}
}

class BackgroundService {
  static bool _inited = false;
  static bool _askedBattery = false; // ask at most once per app launch

  /// Call once from main() (after WidgetsFlutterBinding.ensureInitialized).
  static void init() {
    if (!Platform.isAndroid || _inited) return;
    _inited = true;
    FlutterForegroundTask.initCommunicationPort();
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'visioguard_service',
        channelName: 'VisioGuard di latar belakang',
        channelDescription: 'Menjaga pemantauan sensor tetap aktif saat aplikasi di latar belakang.',
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(showNotification: false, playSound: false),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
        autoRunOnBoot: false,
        allowWakeLock: true, // CPU stays awake with the screen off → timers keep firing
        allowWifiLock: false,
      ),
    );
  }

  /// Start the service (no-op if it is already running). Never throws:
  /// a failure here must not break sensing.
  static Future<void> start() async {
    if (!Platform.isAndroid) return;
    try {
      init();

      final perm = await FlutterForegroundTask.checkNotificationPermission();
      if (perm != NotificationPermission.granted) {
        await FlutterForegroundTask.requestNotificationPermission();
      }
      if (!_askedBattery && !await FlutterForegroundTask.isIgnoringBatteryOptimizations) {
        _askedBattery = true;
        await FlutterForegroundTask.requestIgnoreBatteryOptimization();
      }

      if (await FlutterForegroundTask.isRunningService) return;
      await FlutterForegroundTask.startService(
        serviceId: 256,
        notificationTitle: 'VisioGuard aktif',
        notificationText: 'Memantau sensor di latar belakang',
        callback: backgroundStartCallback,
      );
    } catch (e) {
      debugPrint('BackgroundService.start failed: $e');
    }
  }

  static Future<void> stop() async {
    if (!Platform.isAndroid) return;
    try {
      if (await FlutterForegroundTask.isRunningService) {
        await FlutterForegroundTask.stopService();
      }
    } catch (e) {
      debugPrint('BackgroundService.stop failed: $e');
    }
  }
}
