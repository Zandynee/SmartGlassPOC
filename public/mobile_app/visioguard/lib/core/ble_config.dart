// Must stay in sync with the firmware defines (project_firmware.ino).
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

class BleConfig {
  /// Name the glasses advertise. (The app UI calls them "VisioGuard"; the BLE name is the firmware's.)
  static const deviceName = 'SmartGlasses';

  static final service = Guid('19b10000-e8f2-537e-4f6c-d104768a1214');
  static final tof = Guid('19b10001-e8f2-537e-4f6c-d104768a1214'); // notify  · WORK
  static final imu = Guid('19b10002-e8f2-537e-4f6c-d104768a1214'); // notify  · all states
  static final ppg = Guid('19b10003-e8f2-537e-4f6c-d104768a1214'); // notify  · BASELINE, CHECK
  static final state = Guid('19b10004-e8f2-537e-4f6c-d104768a1214'); // read + notify · "BASELINE_CREATION" | "WORK_MODE" | "CHECK_MODE"
  static final cmd = Guid('19b10005-e8f2-537e-4f6c-d104768a1214'); // write, 1 byte · 1 = WORK_MODE, 2 = CHECK_MODE
}
