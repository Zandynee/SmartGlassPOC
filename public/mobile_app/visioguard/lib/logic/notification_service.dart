// Android system notifications (replaces notify.js / tauri-plugin-notification).
// Written for flutter_local_notifications ^17 — the API of newer majors differs
// (see README).

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class NotificationService {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  int _id = 0;

  Future<void> init() async {
    try {
      const android = AndroidInitializationSettings('@mipmap/ic_launcher');
      await _plugin.initialize(const InitializationSettings(android: android));
      final impl = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await impl?.requestNotificationsPermission(); // Android 13+
      _ready = true;
    } catch (e) {
      // ignore: avoid_print
      print('notification init failed: $e');
    }
  }

  Future<void> show(String title, String body) async {
    if (!_ready) return;
    try {
      // Heads-up popup that slides down over any app, like an incoming message.
      // (Channel importance is fixed by Android when the channel is first created;
      // on a phone that already has this channel, clear the app's data or
      // reinstall to pick up a changed importance.)
      final details = NotificationDetails(
        android: AndroidNotificationDetails(
          'visioguard_alerts',
          'Peringatan VisioGuard',
          channelDescription: 'Jarak layar, postur, istirahat, dan kondisi jantung',
          importance: Importance.max,
          priority: Priority.high,
          category: AndroidNotificationCategory.message,
          visibility: NotificationVisibility.public,
          ticker: title,
          styleInformation: BigTextStyleInformation(body), // show the whole text
        ),
      );
      await _plugin.show(_id++, title, body, details);
    } catch (e) {
      // ignore: avoid_print
      print('notify failed: $e');
    }
  }
}
