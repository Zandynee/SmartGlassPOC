import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../logic/history_utils.dart';

class _CardDef {
  final String id, label, note;
  final double Function(double) progress; // value → 0..1
  final Color Function(double)? color;
  const _CardDef(this.id, this.label, this.note, this.progress, [this.color]);
}

final _cards = <_CardDef>[
  _CardDef('hr', 'Rata-rata Detak Jantung', 'Normal 60–100 bpm', (v) => v / 120),
  _CardDef('fatigue', 'Penurunan RMSSD', 'PRV turun jika ≥ 20', (v) => v / 100,
      (v) => v < 20 ? const Color(0xFF22C55E) : const Color(0xFFEF4444)),
  _CardDef('distance', 'Jarak dengan Layar', 'Aman jika ≥ 40 cm', (v) => v / 60,
      (v) => v >= 40 ? const Color(0xFF3A8DFF) : const Color(0xFFEF4444)),
  _CardDef('posture', 'Postur Baik', 'Kepala tegak', (v) => v / 100,
      (v) => v >= 80 ? const Color(0xFF0D9488) : v >= 50 ? const Color(0xFFF59E0B) : const Color(0xFFEF4444)),
];

class SummaryCards extends StatelessWidget {
  final Map<String, MetricSummary> summary;
  const SummaryCards({super.key, required this.summary});

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final w = (c.maxWidth - 12) / 2;
        return Wrap(spacing: 12, runSpacing: 12, children: [
          for (final d in _cards) SizedBox(width: w, child: _tile(d)),
        ]);
      });

  Widget _tile(_CardDef d) {
    final m = kMetricById[d.id]!;
    final s = summary[d.id] ?? const MetricSummary(null, 0);
    final has = s.avg != null;
    final pct = has ? (d.progress(s.avg!)).clamp(0.0, 1.0).toDouble() : 0.0;
    final color = has && d.color != null ? d.color!(s.avg!) : m.color;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Vg.border),
        boxShadow: const [BoxShadow(color: Color(0x0F000000), blurRadius: 4, offset: Offset(0, 1))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(d.label,
                maxLines: 2,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Vg.slate500)),
          ),
          Container(width: 9, height: 9, decoration: BoxDecoration(color: m.color, shape: BoxShape.circle)),
        ]),
        const SizedBox(height: 8),
        Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Text(formatValue(s.avg, 0), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
          const SizedBox(width: 4),
          Text(m.unit, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Vg.slate500)),
        ]),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: pct, minHeight: 8, backgroundColor: Vg.slate100, valueColor: AlwaysStoppedAnimation(color),
          ),
        ),
        const SizedBox(height: 6),
        Text(d.note, style: const TextStyle(fontSize: 11, color: Vg.slate500)),
        Text('${s.count} data', style: const TextStyle(fontSize: 11, color: Vg.slate500)),
      ]),
    );
  }
}
