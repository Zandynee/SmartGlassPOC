import 'dart:convert';
import 'models.dart';

double _d(Object? v, [double fallback = 0]) => v is num ? v.toDouble() : fallback;

/// {"distance_cm":X,"status":"OK|TOO_CLOSE|OUT_OF_RANGE|SENSOR_ERROR"}
/// distance_cm already has the firmware's 10 cm calibration offset applied.
Tof? parseBleTof(String raw) {
  try {
    final d = jsonDecode(raw) as Map<String, dynamic>;
    if (d['distance_cm'] == null) return null;
    return Tof(_d(d['distance_cm']), (d['status'] as String?) ?? 'UNKNOWN');
  } catch (_) {
    return null;
  }
}

/// {"pitch_deg":X,"fhp_status":"NORMAL|WARNING|CRITICAL|SENSOR_ERROR"}
/// (ax/ay/az/gx/gy/gz are accepted but optional — the current firmware omits them.)
ImuReading? parseBleImu(String raw) {
  try {
    final d = jsonDecode(raw) as Map<String, dynamic>;
    if (d['pitch_deg'] == null) return null;
    final hasAccel = d['ax'] != null && d['ay'] != null && d['az'] != null;
    final hasGyro = d['gx'] != null || d['gy'] != null || d['gz'] != null;
    return ImuReading(
      _d(d['pitch_deg']),
      hasAccel ? Vec3(_d(d['ax']), _d(d['ay']), _d(d['az'])) : null,
      hasGyro ? Vec3(_d(d['gx']), _d(d['gy']), _d(d['gz'])) : null,
      (d['fhp_status'] as String?) ?? 'NORMAL',
    );
  } catch (_) {
    return null;
  }
}

/// {"s":123,"ir":[91234,91310,…],"contact_status":"CONTACT"}   (batch, ~10 samples / 100 ms)
/// Also accepts the old single-sample form {"ir":91234,"contact_status":"CONTACT"}.
PpgBatch? parseBlePpgBatch(String raw) {
  try {
    final d = jsonDecode(raw) as Map<String, dynamic>;
    final ir = d['ir'];
    final List<double> samples;
    if (ir is List) {
      if (ir.isEmpty) return null;
      samples = [for (final v in ir) (v as num).toDouble()];
    } else if (ir is num) {
      samples = [ir.toDouble()];
    } else {
      return null; // "{}" placeholder sent before the first real value
    }
    return PpgBatch(
      seq: (d['s'] as num?)?.toInt() ?? -1,
      ir: samples,
      contact: (d['contact_status'] as String?) ?? 'UNKNOWN',
    );
  } catch (_) {
    return null; // truncated JSON (low MTU) also ends up here
  }
}
