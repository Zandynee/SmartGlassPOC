import 'package:flutter/material.dart';
import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import 'vg_card.dart';

class TofCard extends StatelessWidget {
  final Tof tof;
  final bool live;
  final int safeSeconds;
  const TofCard({super.key, required this.tof, required this.live, required this.safeSeconds});

  static const _barMaxCm = 60.0;

  @override
  Widget build(BuildContext context) {
    final safe = live ? tof.distanceCm >= safeMinCm : null;
    // TOO_CLOSE and OUT_OF_RANGE are valid states; only SENSOR_ERROR is a fault
    final fault = live && tof.status == 'SENSOR_ERROR'; 
    final pct = live ? (tof.distanceCm / _barMaxCm).clamp(0.0, 1.0) : 0.0;
    final barColor = safe == false ? const Color(0xFFEF4444) : Vg.blue;

    return VgCard(
      title: 'Jarak dengan Layar',
      dot: const Color(0xFFF59E0B),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Text(live ? tof.distanceCm.toStringAsFixed(0) : '—',
              style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w800)),
          const SizedBox(width: 6),
          const Text('cm', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Vg.slate500)),
        ]),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: pct,
            minHeight: 10,
            backgroundColor: Vg.slate100,
            valueColor: AlwaysStoppedAnimation(barColor),
          ),
        ),
        const SizedBox(height: 8),
        Text('Aman jika ≥ ${safeMinCm.round()} cm', style: const TextStyle(fontSize: 12, color: Vg.slate500)),
        const SizedBox(height: 10),
        if (!live) const Text('Menunggu data sensor…', style: TextStyle(color: Vg.slate500)),
        if (live && safe == true)
          Text.rich(TextSpan(children: [
            const TextSpan(text: 'Dalam jarak aman selama '),
            TextSpan(text: formatDuration(safeSeconds), style: const TextStyle(fontWeight: FontWeight.w800)),
          ])),
        if (live && safe == false) ...[
          const Text('Terlalu dekat dengan layar!',
              style: TextStyle(fontWeight: FontWeight.w800, color: Vg.red)),
          Text('Jaga jarak minimal ${safeMinCm.round()} cm.'),
        ],
        if (fault)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text('✕ Sensor ToF Error', style: TextStyle(fontSize: 12, color: Vg.red)),
          ),
      ]),
    );
  }
}