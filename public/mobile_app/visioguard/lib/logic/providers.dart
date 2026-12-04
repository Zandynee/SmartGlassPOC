import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../ble/ble_service.dart';
import '../data/session_repo.dart';
import 'notification_service.dart';

final bleProvider = Provider<BleService>((ref) {
  final s = BleService();
  ref.onDispose(s.dispose);
  return s;
});

/// Overridden in main() with the initialised instance.
final notificationServiceProvider =
    Provider<NotificationService>((_) => throw UnimplementedError());

final sessionRepoProvider = Provider<SessionRepo>((_) => SessionRepo());
