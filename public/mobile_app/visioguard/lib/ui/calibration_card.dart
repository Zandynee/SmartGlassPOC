import 'package:flutter/material.dart';
import '../../core/constants.dart' show fmtStamp;
import '../../core/theme.dart';
import '../../logic/calibration.dart';
import 'widgets/head_view.dart';
import 'widgets/vg_card.dart';

String _signed(double v, [int d = 1]) => '${v >= 0 ? '+' : '−'}${v.abs().toStringAsFixed(d)}';

/// Posture against the user's baseline. The baseline itself is made once, by the
/// wizard (BASELINE_CREATION); there is no manual "Kalibrasi" button any more.
class CalibrationCard extends StatelessWidget {
  final bool live;
  final PostureView posture;
  final UserBaseline? baseline;

  const CalibrationCard({
    super.key,
    required this.live,
    required this.posture,
    required this.baseline,
  });

  @override
  Widget build(BuildContext context) {
    String title = 'Hubungkan VisioGuard untuk melihat postur';
    String? hint;
    Color tone = Vg.slate500;
    Color dot = Vg.slate400;

    if (live && baseline == null) {
      title = 'Baseline belum tersedia';
      tone = Vg.amber;
      dot = const Color(0xFFF59E0B);
      hint = 'Baseline dibuat saat kacamata baru dinyalakan. Nyalakan ulang kacamata untuk membuatnya.';
    } else if (live) {
      switch (posture.level) {
        case PostureLevel.normal:
          title = 'Postur sesuai baseline';
          tone = Vg.green;
          dot = const Color(0xFF22C55E);
          break;
        case PostureLevel.warning:
          title = 'Kepala mulai menyimpang dari baseline';
          tone = Vg.amber;
          dot = const Color(0xFFF59E0B);
          hint = 'Selisih pitch ${_signed(posture.deltaDeg)}° — luruskan kembali kepala Anda.';
          break;
        case PostureLevel.critical:
          title = 'Postur kepala buruk';
          tone = Vg.red;
          dot = const Color(0xFFEF4444);
          hint = 'Selisih pitch ${_signed(posture.deltaDeg)}° dari baseline. Tegakkan kepala Anda.';
          break;
        case PostureLevel.unknown:
          title = 'Menunggu data postur…';
          break;
      }
    }

    final b = baseline;

    return VgCard(
      title: 'Kalibrasi dan Visualisasi',
      dot: dot,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: tone, height: 1.2)),
        if (hint != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(hint, style: const TextStyle(fontSize: 13, color: Vg.slate500)),
          ),
        if (b != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Baseline dibuat ${fmtStamp(b.at)}\n'
              'Pitch tegak (θref) ${b.thetaRef.toStringAsFixed(1)}°\n'
              'PRV (Pendekatan HRV): SDNN ${b.hrv.sdnn.round()} ms · RMSSD ${b.hrv.rmssd.round()} ms · '
              'pNN50 ${b.hrv.pnn50.round()}% · ${b.hrv.meanHr.round()} bpm',
              style: const TextStyle(fontSize: 12, color: Vg.slate500, height: 1.5),
            ),
          ),
        const SizedBox(height: 14),
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Container(
            height: 240,
            decoration: BoxDecoration(border: Border.all(color: Vg.border), borderRadius: BorderRadius.circular(12)),
            // Only pitch exists (no roll/yaw): the head nods by the deviation from the baseline.
            child: HeadView(roll: 0, pitch: live ? posture.deltaDeg : 0, yaw: 0),
          ),
        ),
      ]),
    );
  }
}
