import 'dart:math' as math;
import '../data/models.dart';

double _deg(double rad) => rad * 180 / math.pi;

/// Roll & pitch (degrees) from an accelerometer vector (imuService.computeAngles).
({double roll, double pitch}) computeAngles(Vec3 a) {
  final roll = _deg(math.atan2(a.y, a.z));
  final denom = math.sqrt(a.y * a.y + a.z * a.z);
  final pitch = denom == 0 ? 0.0 : _deg(math.atan(-a.x / denom));
  return (roll: roll, pitch: pitch);
}

/// Integrate yaw from gyro Z (°/s) over dt seconds, wrapped to [-180, 180].
double integrateYaw(double prev, double gyroZ, [double dt = 0.1]) {
  var yaw = prev + gyroZ * dt;
  if (yaw > 180) yaw -= 360;
  if (yaw < -180) yaw += 360;
  return yaw;
}

double wrap180(double a) => (((a + 180) % 360) + 360) % 360 - 180;
