import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme.dart';
import 'logic/background_service.dart';
import 'logic/notification_service.dart';
import 'logic/providers.dart';
import 'ui/app_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  BackgroundService.init(); // foreground-service config (service starts when live)

  final notifications = NotificationService();
  await notifications.init();

  runApp(ProviderScope(
    overrides: [notificationServiceProvider.overrideWithValue(notifications)],
    child: const VisioGuardApp(),
  ));
}

class VisioGuardApp extends StatelessWidget {
  const VisioGuardApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'VisioGuard',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: const AppShell(),
      );
}
