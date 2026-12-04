// logic/calibration.dart

import '../data/models.dart';
import 'hrv_engine.dart';
import 'imu_math.dart';

/// The user's saved baseline. The two halves are independent and either may be
/// missing: [thetaRef] is the IMU (upright pitch) part, [hrv] is the PPG part.
class UserBaseline {
  final double? thetaRef; // null = no IMU / posture baseline
  final HrvBaseline? hrv; // null = no PPG / HRV baseline
  final DateTime at;

  const UserBaseline({
    this.thetaRef,
    this.hrv,
    required this.at,
  });

  bool get hasImu => thetaRef != null;
  bool get hasPpg => hrv != null;
}

enum PostureLevel { normal, warning, critical, unknown }

class PostureView {
  final PostureLevel level;
  final double deltaDeg;
  final bool isBad;
  final bool calibrated;

  const PostureView({
    required this.level,
    required this.deltaDeg,
    required this.isBad,
    required this.calibrated,
  });
}

/// Evaluates head posture. If a baseline exists, it re-classifies against it 
/// (Tier 3). If no baseline exists, it maps the firmware's native status (Tier 1/2).
PostureView computePosture({
  required UserBaseline? baseline,
  required bool live,
  required double pitch,
  required String fhpStatus,
}) {
  if (!live) return const PostureView(level: PostureLevel.unknown, deltaDeg: 0, isBad: false, calibrated: false);

  final ref = baseline?.thetaRef;
  if (ref != null) {
    // Re-classify against the user's calibration baseline
    final delta = wrap180(pitch - ref);
    final abs = delta.abs();
    
    final level = abs >= 30 
        ? PostureLevel.critical 
        : (abs >= 15 ? PostureLevel.warning : PostureLevel.normal);
        
    return PostureView(
      level: level,
      deltaDeg: delta,
      isBad: level != PostureLevel.normal,
      calibrated: true,
    );
  } else {
    // Map the firmware's native classification
    final level = switch (fhpStatus) {
      'CRITICAL' => PostureLevel.critical,
      'WARNING'  => PostureLevel.warning,
      'NORMAL'   => PostureLevel.normal,
      _          => PostureLevel.unknown,
    };
    
    return PostureView(
      level: level,
      deltaDeg: 0,
      isBad: level == PostureLevel.critical || level == PostureLevel.warning,
      calibrated: false,
    );
  }
}

/// 0..100 value stored in ppg_readings.fatigue_index for the history chart: the RMSSD drop
/// of the last check vs. the baseline, in percent (0 when RMSSD did not drop).
double fatigueIndexOf(FatigueResult res) => (-res.rmssd.pct).clamp(0.0, 100.0).toDouble();
