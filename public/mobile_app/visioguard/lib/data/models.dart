class Vec3 {
  final double x, y, z;
  const Vec3(this.x, this.y, this.z);
}

class Imu {
  final Vec3 accel;
  final Vec3 gyro;
  final String fhpStatus;
  const Imu({required this.accel, required this.gyro, this.fhpStatus = 'NORMAL'});

  static const initial = Imu(accel: Vec3(0, 0, 1), gyro: Vec3(0, 0, 0));

  Imu copyWith({Vec3? accel, Vec3? gyro, String? fhpStatus}) => Imu(
        accel: accel ?? this.accel,
        gyro: gyro ?? this.gyro,
        fhpStatus: fhpStatus ?? this.fhpStatus,
      );
}

/// What the IMU characteristic carries (before merging into [Imu]).
class ImuReading {
  final double pitch;
  final Vec3? accel; // null when the firmware only sends pitch_deg / fhp_status
  final Vec3? gyro;
  final String fhpStatus;
  const ImuReading(this.pitch, this.accel, this.gyro, this.fhpStatus);
}

/// One PPG notification from the firmware (ppgReadBatch):
///   {"s":123,"ir":[91234,91310,…],"contact_status":"CONTACT"}
/// `ir` holds consecutive samples at 100 Hz (oldest first); `s` increments per
/// packet, so a gap means a lost packet.
class PpgBatch {
  final int seq; // -1 when the firmware did not send one
  final List<double> ir;
  final String contact; // CONTACT | NO_CONTACT | SENSOR_ERROR | UNKNOWN
  const PpgBatch({required this.seq, required this.ir, required this.contact});
}

class Tof {
  final double distanceCm;
  final String status;
  const Tof(this.distanceCm, this.status);
  static const initial = Tof(0, 'UNKNOWN');
}

class Ppg {
  final double hrBpm;
  final double fatigueIndex;
  final String fatigueStatus; // UNKNOWN | NO_CONTACT | FRESH | FATIGUED
  final int irRaw;
  final int redRaw;
  final bool hrDetectable;
  const Ppg({
    required this.hrBpm,
    required this.fatigueIndex,
    required this.fatigueStatus,
    required this.irRaw,
    required this.redRaw,
    required this.hrDetectable,
  });

  static const initial = Ppg(
    hrBpm: 0, fatigueIndex: 0, fatigueStatus: 'UNKNOWN',
    irRaw: 0, redRaw: 0, hrDetectable: false,
  );
}

class AppNotification {
  final int id;
  final String level; // info | warning | danger
  final String message;
  final DateTime at;
  const AppNotification(this.id, this.level, this.message, this.at);
}
