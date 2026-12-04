import 'package:flutter/material.dart';
import '../../ble/glasses_link.dart' show GlassesState;
import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../logic/flow_engine.dart' show FlowSnapshot;
import '../../logic/hrv_engine.dart' show HrvStatus, IndicatorDelta;
import 'vg_card.dart';

/// Replaces the old Heart Rate card. Fatigue is no longer a live number: it is
/// the result of an explicit 2-minute HRV check (CHECK_MODE) against the baseline.
/// Shows: HR of the last valid HRV window, Timer_D (continuous work time), the
/// last check result with its indicators, and a button to start a check now.
class FatigueCard extends StatelessWidget {
  final FlowSnapshot flow;
  final bool live;
  final VoidCallback onCheck;
  const FatigueCard({super.key, required this.flow, required this.live, required this.onCheck});

  @override
  Widget build(BuildContext context) {
    final res = flow.lastFatigue;
    final work = live && flow.glasses == GlassesState.workMode;
    final canCheck = work && flow.savedBaselineAvailable;

    // status pill
    String pillText = 'Belum diperiksa';
    Color pillBg = Vg.slate100, pillFg = Vg.slate500;
    if (res != null) {
      switch (res.status) {
        case HrvStatus.lowered:
          pillText = 'PRV turun';
          pillBg = const Color(0xFFFEE2E2);
          pillFg = Vg.red;
        case HrvStatus.mild:
          pillText = 'Sedikit turun';
          pillBg = const Color(0xFFFEF3C7);
          pillFg = Vg.amber;
        case HrvStatus.stable:
          pillText = 'Stabil';
          pillBg = const Color(0xFFDCFCE7);
          pillFg = Vg.green;
      }
    }

    final secs = flow.workSeconds;
    final due = secs >= workCheckThresholdSec;
    final pct = live ? (secs / workCheckThresholdSec).clamp(0.0, 1.0).toDouble() : 0.0;

    return VgCard(
      title: 'Kelelahan',
      dot: res?.fatigued == true ? const Color(0xFFEF4444) : const Color(0xFF8B5CF6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 112,
            height: 112,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Vg.blueSoft,
              border: Border.all(color: Vg.blue, width: 4),
            ),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text(live && flow.liveBpm > 0 ? '${flow.liveBpm.round()}' : '—',
                  style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, height: 1)),
              const SizedBox(height: 4),
              const Text('bpm', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Vg.slate500)),
            ]),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
                decoration: BoxDecoration(color: pillBg, borderRadius: BorderRadius.circular(20)),
                child: Text(pillText, style: TextStyle(fontWeight: FontWeight.w700, color: pillFg)),
              ),
              const SizedBox(height: 8),
              Text(
                res == null
                    ? 'Belum ada pemeriksaan pada sesi ini'
                    : switch (res.status) {
                        HrvStatus.lowered => 'PRV turun dibanding baseline',
                        HrvStatus.mild => 'RMSSD turun sedikit dibanding baseline',
                        HrvStatus.stable => 'PRV stabil dibanding baseline',
                      },
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Vg.slate500),
              ),
              if (res != null)
                Text(
                    'RMSSD ${res.rmssd.pct >= 0 ? '+' : '−'}${res.rmssd.pct.abs().toStringAsFixed(0)}% · '
                    '${res.validWindows} dari ${res.totalWindows} window valid · ${fmtStamp(res.at)}',
                    style: const TextStyle(fontSize: 12, color: Vg.slate500)),
              const SizedBox(height: 2),
              const Text('Detak jantung dari window PRV (Pendekatan HRV) terakhir',
                  style: TextStyle(fontSize: 11, color: Vg.slate400)),
            ]),
          ),
        ]),
        const SizedBox(height: 14),

        // Timer_D
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          const Text('Waktu kerja berkelanjutan',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Vg.slate500)),
          Text(live ? formatDuration(secs) : '—', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
        ]),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: pct,
            minHeight: 8,
            backgroundColor: Vg.slate100,
            valueColor: AlwaysStoppedAnimation(due ? const Color(0xFFF59E0B) : Vg.tabActive),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          !live
              ? 'Menunggu data sensor'
              : !work
                  ? 'Timer berjalan saat Mode Kerja'
                  : due
                      ? 'Sudah waktunya cek kelelahan'
                      : 'Cek kelelahan dalam ${formatDuration(workCheckThresholdSec - secs)}',
          style: const TextStyle(fontSize: 12, color: Vg.slate500),
        ),
        if (work && !flow.savedBaselineAvailable)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              'Baseline PPG belum tersedia di aplikasi ini. Nyalakan ulang kacamata dan pilih PPG untuk membuatnya.',
              style: TextStyle(fontSize: 12, color: Vg.amber),
            ),
          ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: canCheck ? onCheck : null,
          icon: const Icon(Icons.favorite_border, size: 18),
          label: const Text('Periksa kelelahan sekarang'),
          style: OutlinedButton.styleFrom(
            backgroundColor: Colors.white,
            foregroundColor: Vg.tabActive,
            side: const BorderSide(color: Vg.pillBorder),
            shape: const StadiumBorder(),
            minimumSize: const Size(0, 40),
            padding: const EdgeInsets.symmetric(horizontal: 18),
            textStyle: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),

        // last check, indicator by indicator
        if (res != null)
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Detail pemeriksaan terakhir', style: TextStyle(fontSize: 12, color: Vg.slate500)),
              children: [
                _ind('RMSSD', res.rmssd, 'ms'),
                _ind('SDNN', res.sdnn, 'ms'),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Median window valid dibanding median baseline. PRV (Pendekatan HRV) dianggap turun jika RMSSD turun '
                    '≥ ${(fatigueDropRmssd * 100).round()}% dan SDNN ikut turun. Bukan alat medis.',
                    style: const TextStyle(fontSize: 11, color: Vg.slate400),
                  ),
                ),
              ],
            ),
          ),
      ]),
    );
  }

  Widget _ind(String label, IndicatorDelta? d, String unit) {
    final c = d?.dropped == true ? Vg.red : null;
    final String text;
    if (d == null) {
      text = '—';
    } else {
      final p = '${d.pct >= 0 ? '+' : '−'}${d.pct.abs().toStringAsFixed(0)}%';
      text = '${d.base.toStringAsFixed(0)} → ${d.now.toStringAsFixed(0)} $unit  ($p)';
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(children: [
        SizedBox(width: 56, child: Text(label, style: const TextStyle(fontSize: 12, color: Vg.slate400))),
        Expanded(
          child: Text(text,
              style: TextStyle(fontSize: 12, fontFamily: 'monospace', fontWeight: FontWeight.w600, color: c)),
        ),
      ]),
    );
  }
}
