import '../ble/glasses_link.dart';
import '../data/models.dart';
import 'calibration.dart';
import 'flow_engine.dart';
import 'imu_math.dart';
import 'session_summary.dart';

const _u = Object(); // "not provided" marker so nullable fields can be set to null

class SensorsState {
  final Imu imu;
  final double yaw;
  final double? pitchOverride; // pitch_deg from the glasses
  final bool hasAccel; // the firmware also sends ax/ay/az (roll/yaw available)
  final Tof tof;
  final Ppg ppg;
  final bool simulating;
  final BleLink link;
  final String? bleError;
  final UserBaseline? baseline; // saved on the phone (BASELINE_CREATION result)
  final List<AppNotification> notifications;
  final int safeSeconds;

  // Offline mode (unexpected BLE drop) — accumulated data is kept.
  final bool offline;
  final bool reconnecting; // the 30 s retry window is running
  final int reconnectLeftSec;

  final FlowSnapshot flow; // firmware state + wizard / Timer_D / check progress
  final SessionSummary? summary; // set by endSession(), cleared by the UI

  SensorsState({
    required this.imu,
    required this.yaw,
    required this.pitchOverride,
    required this.hasAccel,
    required this.tof,
    required this.ppg,
    required this.simulating,
    required this.link,
    required this.bleError,
    required this.baseline,
    required this.notifications,
    required this.safeSeconds,
    required this.offline,
    required this.reconnecting,
    required this.reconnectLeftSec,
    required this.flow,
    required this.summary,
  });

  factory SensorsState.initial() => SensorsState(
        imu: Imu.initial,
        yaw: 0,
        pitchOverride: null,
        hasAccel: false,
        tof: Tof.initial,
        ppg: Ppg.initial,
        simulating: false,
        link: BleLink.disconnected,
        bleError: null,
        baseline: null,
        notifications: const [],
        safeSeconds: 0,
        offline: false,
        reconnecting: false,
        reconnectLeftSec: 0,
        flow: FlowSnapshot.initial,
        summary: null,
      );

  bool get connected => link == BleLink.connected;
  bool get isConnecting =>
      !reconnecting && (link == BleLink.scanning || link == BleLink.connecting);
  bool get live => connected || simulating;

  /// Keep the foreground service alive while monitoring OR while searching again.
  bool get keepAlive => live || offline || reconnecting;

  GlassesState get glasses => flow.glasses;

  // Raw orientation. roll/yaw only exist when the firmware sends accel/gyro.
  late final double roll = hasAccel ? computeAngles(imu.accel).roll : 0;
  late final double pitch =
      pitchOverride ?? (hasAccel ? computeAngles(imu.accel).pitch : 0);

  /// Posture deviation from the baseline (computed on the phone).
  late final PostureView posture = computePosture(
    baseline: baseline,
    live: live,
    pitch: pitch,
    fhpStatus: imu.fhpStatus,
  );

  SensorsState copyWith({
    Imu? imu,
    double? yaw,
    Object? pitchOverride = _u,
    bool? hasAccel,
    Tof? tof,
    Ppg? ppg,
    bool? simulating,
    BleLink? link,
    Object? bleError = _u,
    Object? baseline = _u,
    List<AppNotification>? notifications,
    int? safeSeconds,
    bool? offline,
    bool? reconnecting,
    int? reconnectLeftSec,
    FlowSnapshot? flow,
    Object? summary = _u,
  }) =>
      SensorsState(
        imu: imu ?? this.imu,
        yaw: yaw ?? this.yaw,
        pitchOverride: identical(pitchOverride, _u) ? this.pitchOverride : pitchOverride as double?,
        hasAccel: hasAccel ?? this.hasAccel,
        tof: tof ?? this.tof,
        ppg: ppg ?? this.ppg,
        simulating: simulating ?? this.simulating,
        link: link ?? this.link,
        bleError: identical(bleError, _u) ? this.bleError : bleError as String?,
        baseline: identical(baseline, _u) ? this.baseline : baseline as UserBaseline?,
        notifications: notifications ?? this.notifications,
        safeSeconds: safeSeconds ?? this.safeSeconds,
        offline: offline ?? this.offline,
        reconnecting: reconnecting ?? this.reconnecting,
        reconnectLeftSec: reconnectLeftSec ?? this.reconnectLeftSec,
        flow: flow ?? this.flow,
        summary: identical(summary, _u) ? this.summary : summary as SessionSummary?,
      );
}
