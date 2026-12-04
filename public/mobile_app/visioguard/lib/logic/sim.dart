import 'dart:math';
import '../data/models.dart';

final _rnd = Random();
double _r() => _rnd.nextDouble();
double _lerp(double a, double b, double t) => a * (1 - t) + b * t;

Vec3 _blend(Vec3 p, Vec3 n, double t) =>
    Vec3(_lerp(p.x, n.x, t), _lerp(p.y, n.y, t), _lerp(p.z, n.z, t));

/// Next simulated IMU frame (call every 20 ms).
Imu nextSimulatedImu(Imu prev) {
  final accel = Vec3((_r() - 0.5) * 2, (_r() - 0.5) * 2, 0.5 + _r() * 1.5);
  final gyro = Vec3((_r() - 0.5) * 200, (_r() - 0.5) * 200, (_r() - 0.5) * 200);
  return prev.copyWith(
    accel: _blend(prev.accel, accel, 0.2),
    gyro: _blend(prev.gyro, gyro, 0.2),
  );
}

/// Next simulated ToF reading (call every 50 ms).
Tof nextSimulatedTof(Tof prev) {
  final raw = prev.distanceCm + (_r() - 0.5) * 6;
  return Tof(raw.clamp(10.0, 50.0).toDouble(), 'OK');
}
