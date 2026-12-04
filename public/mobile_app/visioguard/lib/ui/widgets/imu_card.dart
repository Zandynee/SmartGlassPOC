import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../logic/calibration.dart';
import 'vg_card.dart';

/// The firmware's IMU characteristic carries only pitch + a status, so this card
/// shows pitch (relative to the baseline when there is one) and the two statuses.
class ImuCard extends StatelessWidget {
  final double pitch; // raw, degrees
  final String fhpStatus; // firmware: NORMAL | WARNING | CRITICAL | SENSOR_ERROR
  final PostureView posture;
  final UserBaseline? baseline;
  final bool live;
  const ImuCard({
    super.key,
    required this.pitch,
    required this.fhpStatus,
    required this.posture,
    required this.baseline,
    required this.live,
  });

  static String _num(double v, {bool signed = false}) =>
      '${signed ? (v >= 0 ? '+' : '−') : ''}${(signed ? v.abs() : v).toStringAsFixed(1)}';

  static String _level(PostureLevel l) => switch (l) {
        PostureLevel.normal => 'Baik',
        PostureLevel.warning => 'Menyimpang',
        PostureLevel.critical => 'Buruk',
        PostureLevel.unknown => '—',
      };

  static String _fhp(String s) => switch (s) {
        'NORMAL' => 'Normal',
        'WARNING' => 'Peringatan',
        'CRITICAL' => 'Kritis',
        'SENSOR_ERROR' => 'Sensor error',
        _ => s.isEmpty ? '—' : s,
      };

  @override
  Widget build(BuildContext context) {
    final ref = baseline?.thetaRef; // null when no IMU baseline was saved
    final bad = live && posture.isBad;
    final rows = <(String, String, bool)>[
      if (ref != null) ('Δ Pitch (°)', live ? _num(posture.deltaDeg, signed: true) : '—', bad),
      ('Pitch${ref != null ? ' mentah' : ''} (°)', live ? _num(pitch) : '—', ref == null && bad),
      if (ref != null) ('θref (°)', _num(ref), false),
      ('Postur', live ? _level(posture.level) : '—', bad),
      ('Status kacamata', live ? _fhp(fhpStatus) : '—', false),
    ];

    return VgCard(
      title: 'Data Sensor',
      dot: const Color(0xFF0D9488),
      child: Column(children: [
        for (var i = 0; i < rows.length; i++) _row(rows[i].$1, rows[i].$2, rows[i].$3, last: i == rows.length - 1),
      ]),
    );
  }

  Widget _row(String label, String value, bool bad, {bool last = false}) {
    final c = bad ? Vg.red : null;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: last ? null : const Border(bottom: BorderSide(color: Vg.slate100)),
      ),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: c ?? Vg.slate500)),
        Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: c)),
      ]),
    );
  }
}
