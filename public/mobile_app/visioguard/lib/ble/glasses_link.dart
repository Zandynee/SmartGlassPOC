// The glasses, as seen by the app (Tier 3). Two implementations:
//   BleService   – the real firmware over Bluetooth LE
//   SimGlasses   – a virtual firmware (same state machine) for testing
// Everything above this interface is identical for both.

import 'dart:async';

enum BleLink { disconnected, scanning, connecting, connected }

/// Firmware hierarchical-state-machine states, from stateChar.
enum GlassesState { unknown, baselineCreation, workMode, checkMode }

/// "BASELINE_CREATION" | "WORK_MODE" | "CHECK_MODE" (anything else → unknown)
GlassesState parseGlassesState(String raw) {
  switch (raw.toUpperCase().replaceAll(RegExp(r'[^A-Z_]'), '')) {
    case 'BASELINE_CREATION':
      return GlassesState.baselineCreation;
    case 'WORK_MODE':
      return GlassesState.workMode;
    case 'CHECK_MODE':
      return GlassesState.checkMode;
    default:
      return GlassesState.unknown;
  }
}

/// Bytes written to cmdChar.
class GlassCmd {
  static const workMode = 1; // go to WORK_MODE (unlock after baseline / back from check)
  static const checkMode = 2; // go to CHECK_MODE (fatigue measurement)
}

abstract class GlassesLink {
  /// Raw JSON strings, exactly as sent by the firmware.
  Stream<String> get imu; // {"pitch_deg":x,"fhp_status":"…"}
  Stream<String> get tof; // {"distance_cm":x,"status":"…"}            (WORK_MODE only)
  Stream<String> get ppg; // {"ir":x,"red":x,"contact_status":"…"}     (BASELINE / CHECK only)

  /// Firmware state. Emitted on every change AND once right after (re)connecting.
  Stream<GlassesState> get state;
  Stream<BleLink> get link;

  /// True while WE are tearing the link down (so it is not reported as a drop).
  bool get wasUserDisconnect;

  Future<void> connect();
  Future<void> reconnect();
  Future<void> disconnect();

  /// Write one byte to cmdChar (see [GlassCmd]).
  Future<void> sendCommand(int cmd);

  void dispose();
}
