import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../logic/flow_engine.dart';
import '../../logic/hrv_engine.dart';
import '../../logic/sensors_controller.dart';
import '../../logic/sensors_state.dart';
import '../widgets/oscilloscope.dart';
import '../widgets/vg_card.dart';

class CheckModeScreen extends ConsumerWidget {
  const CheckModeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sensorsProvider);
    final c = ref.read(sensorsProvider.notifier);
    final f = s.flow;

    final Widget content;
    if (f.checkPhase == CheckPhase.done && f.checkResult != null) {
      content = _buildResult(context, ref, f.checkResult!, c);
    } else {
      content = _buildMeasuring(s, c, f);
    }

    // Back button: abandon the check and return to work mode (Timer_D is kept).
    return Column(children: [
      Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
          child: TextButton.icon(
            onPressed: c.cancelCheck,
            icon: const Icon(Icons.arrow_back_rounded, size: 20),
            label: const Text('Kembali ke Mode Kerja'),
            style: TextButton.styleFrom(foregroundColor: Vg.slate500),
          ),
        ),
      ),
      Expanded(child: content),
    ]);
  }

  Widget _buildMeasuring(SensorsState s, SensorsController c, FlowSnapshot f) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          const Icon(Icons.favorite, size: 48, color: Color(0xFFEF4444)),
          const SizedBox(height: 16),
          const Text('Pemeriksaan Kelelahan', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Text(
              'Taruh kacamata di meja dan biarkan diam. Tempelkan jari telunjuk pada sensor (tekanan sedang) '
              'selama ${formatDuration(checkWindowCount * hrvWindowSec)}.',
              textAlign: TextAlign.center, style: const TextStyle(color: Vg.slate500)),
          const SizedBox(height: 32),

          VgCard(
            title: 'Sedang Mengukur',
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                  'Window ${f.checkWindowsDone}/$checkWindowCount selesai · ${f.checkWindowsValid} valid '
                  '· ${(f.checkProgress * 100).round()}%',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: f.checkProgress,
                  minHeight: 12,
                  backgroundColor: Vg.slate100,
                  valueColor: const AlwaysStoppedAnimation(Vg.tabActive),
                ),
              ),
              const SizedBox(height: 16),
              Oscilloscope(engine: c.ppgEngine, live: s.live && f.checkPhase == CheckPhase.measuring),
              if (f.note != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text('✕ ${f.note}', style: const TextStyle(fontSize: 12, color: Vg.red)),
                ),
            ]),
          ),
          
          if (f.checkPhase == CheckPhase.failed) ...[
            const SizedBox(height: 24),
            Text(f.checkFailReason ?? 'Gagal memeriksa.',
                textAlign: TextAlign.center, style: const TextStyle(color: Vg.red, fontWeight: FontWeight.w600)),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: c.restartCheck,
              style: FilledButton.styleFrom(backgroundColor: Vg.tabActive),
              child: const Text('Coba Lagi'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: c.continueWorking,
              child: const Text('Batal & Lanjut Kerja', style: TextStyle(color: Vg.slate500)),
            ),
          ],
        ]),
      ),
    );
  }

 Widget _buildResult(BuildContext context, WidgetRef ref, FatigueResult res, SensorsController c) {
    final (title, msg, color, icon) = switch (res.status) {
      HrvStatus.lowered => (
          'PRV Turun',
          'PRV turun dibanding baseline, pertimbangkan istirahat.',
          Vg.red,
          Icons.warning_rounded
        ),
      HrvStatus.mild => (
          'RMSSD Sedikit Turun',
          'RMSSD turun dibanding baseline, tetapi SDNN belum. Perhatikan kondisi Anda.',
          Vg.amber,
          Icons.info_rounded
        ),
      HrvStatus.stable => (
          'PRV Stabil',
          'PRV Anda stabil dibanding baseline.',
          Vg.green,
          Icons.check_circle_rounded
        ),
    };

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, size: 56, color: color),
          const SizedBox(height: 16),
          Text(title, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: color)),
          const SizedBox(height: 8),
          Text(msg, textAlign: TextAlign.center, style: const TextStyle(color: Vg.slate500)),
          const SizedBox(height: 32),

          VgCard(
            title: 'Perubahan terhadap baseline',
            child: Column(children: [
              _ind('RMSSD', res.rmssd, 'ms'),
              _ind('SDNN', res.sdnn, 'ms'),
              Row(children: [
                const SizedBox(width: 56, child: Text('Kualitas', style: TextStyle(fontSize: 13, color: Vg.slate500))),
                Text('${res.validWindows} dari ${res.totalWindows} window valid',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                const SizedBox(width: 56, child: Text('HR', style: TextStyle(fontSize: 11, color: Vg.slate400))),
                Text('${res.meanHr.round()} bpm', style: const TextStyle(fontSize: 11, color: Vg.slate400)),
              ]),
            ]),
          ),
          const SizedBox(height: 12),
          const Text('Ini saran ringan berdasarkan PRV (Pendekatan HRV), bukan diagnosis dan bukan alat medis.',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: Vg.slate400)),
          const SizedBox(height: 24),

          FilledButton(
            onPressed: c.continueWorking, // resets Timer_D, back to WORK_MODE
            style: FilledButton.styleFrom(
              backgroundColor: Vg.tabActive,
              minimumSize: const Size(double.infinity, 50),
            ),
            child: const Text('Istirahat sekarang'),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: c.restartCheck,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(double.infinity, 50),
            ),
            child: const Text('Ukur ulang'),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: c.disconnectBle, // AppShell shows the summary
            style: OutlinedButton.styleFrom(
              foregroundColor: Vg.red,
              side: const BorderSide(color: Color(0xFFFCA5A5)),
              minimumSize: const Size(double.infinity, 50),
            ),
            child: const Text('Akhiri Sesi'),
          ),
        ]),
      ),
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
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(children: [
        SizedBox(width: 56, child: Text(label, style: const TextStyle(fontSize: 13, color: Vg.slate500))),
        Expanded(
          child: Text(text,
              style: TextStyle(fontSize: 13, fontFamily: 'monospace', fontWeight: FontWeight.w700, color: c)),
        ),
      ]),
    );
  }
}