import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../logic/flow_engine.dart';
import '../../logic/sensors_controller.dart';
import '../../logic/sensors_state.dart';
import '../widgets/oscilloscope.dart';
import '../widgets/vg_card.dart';

/// Baseline wizard.
///   choose  → pick which parts to record (PPG / IMU / both) or reuse the saved baseline
///   ppg     → 6 HRV windows (only if PPG chosen)
///   posture → 5 s upright capture (only if IMU chosen)
/// The back button returns one level: step → choose → leave (disconnect).
class BaselineWizard extends ConsumerStatefulWidget {
  const BaselineWizard({super.key});

  @override
  ConsumerState<BaselineWizard> createState() => _BaselineWizardState();
}

class _BaselineWizardState extends ConsumerState<BaselineWizard> {
  bool _ppg = true;
  bool _imu = true;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sensorsProvider);
    final c = ref.read(sensorsProvider.notifier);
    final f = s.flow;
    final choosing = f.bStep == BaselineStep.choose;

    return Column(children: [
      // ── back button ──
      Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
          child: TextButton.icon(
            onPressed: f.bStep == BaselineStep.saving
                ? null
                : choosing
                    ? c.disconnectBle
                    : c.backToBaselineChoice,
            icon: const Icon(Icons.arrow_back_rounded, size: 20),
            label: Text(choosing ? 'Kembali (putuskan)' : 'Kembali'),
            style: TextButton.styleFrom(foregroundColor: Vg.slate500),
          ),
        ),
      ),
      Expanded(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: choosing ? _choose(context, s, c, f) : _steps(context, s, c, f),
          ),
        ),
      ),
    ]);
  }

  // ───────────── choice screen ─────────────
  Widget _choose(BuildContext context, SensorsState s, SensorsController c, FlowSnapshot f) {
    final saved = s.baseline;
    final canStart = _ppg || _imu;

    return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      const Icon(Icons.tune, size: 48, color: Vg.tabActive),
      const SizedBox(height: 16),
      const Text('Baseline', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
      const SizedBox(height: 8),
      const Text('Pilih bagian baseline yang ingin direkam. Hasilnya disimpan di ponsel dan tetap dipakai '
          'setelah aplikasi ditutup.',
          textAlign: TextAlign.center, style: TextStyle(color: Vg.slate500)),
      const SizedBox(height: 24),

      if (saved != null)
        Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFF3F8FF),
            border: Border.all(color: Vg.pillBorder),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Baseline tersimpan · ${fmtStamp(saved.at)}',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            const SizedBox(height: 4),
            Text(
              'PPG (HRV): ${saved.hasPpg ? 'ada' : 'belum ada'}   ·   '
              'IMU (postur): ${saved.hasImu ? 'ada' : 'belum ada'}',
              style: const TextStyle(fontSize: 12, color: Vg.slate500),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: c.useSavedBaseline,
              style: FilledButton.styleFrom(backgroundColor: Vg.tabActive),
              child: const Text('Pakai baseline tersimpan'),
            ),
          ]),
        ),

      VgCard(
        title: 'Rekam baseline baru',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _ppg,
            onChanged: (v) => setState(() => _ppg = v ?? false),
            title: const Text('PPG (detak jantung / HRV)', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text('${baselineWindowCount * hrvWindowSec ~/ 60} menit · jari di sensor, kacamata diam di meja',
                style: const TextStyle(fontSize: 12)),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _imu,
            onChanged: (v) => setState(() => _imu = v ?? false),
            title: const Text('IMU (postur kepala)', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text('$postureCaptureSec detik · pakai kacamata, duduk tegak',
                style: const TextStyle(fontSize: 12)),
          ),
          if (saved != null && !(_ppg && _imu))
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text('Bagian yang tidak dipilih tetap memakai data tersimpan.',
                  style: TextStyle(fontSize: 12, color: Vg.slate500)),
            ),
          if (!canStart)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text('Pilih minimal satu.', style: TextStyle(fontSize: 12, color: Vg.red)),
            ),
          if (f.note != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('✕ ${f.note}', style: const TextStyle(fontSize: 12, color: Vg.red)),
            ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: canStart ? () => c.beginBaseline(ppg: _ppg, imu: _imu) : null,
              style: FilledButton.styleFrom(backgroundColor: Vg.tabActive, minimumSize: const Size(0, 48)),
              child: Text(_ppg && _imu
                  ? 'Mulai (PPG + IMU)'
                  : _ppg
                      ? 'Mulai (PPG saja)'
                      : 'Mulai (IMU saja)'),
            ),
          ),
        ]),
      ),
    ]);
  }

  // ───────────── recording steps ─────────────
  Widget _steps(BuildContext context, SensorsState s, SensorsController c, FlowSnapshot f) {
    int n = 0;
    final ppgNo = f.wantPpg ? ++n : 0;
    final imuNo = f.wantImu ? ++n : 0;

    return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      const Icon(Icons.tune, size: 48, color: Vg.tabActive),
      const SizedBox(height: 16),
      const Text('Membuat Baseline Baru', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
      const SizedBox(height: 8),
      const Text('VisioGuard perlu merekam kondisi awal Anda sebelum mulai bekerja.',
          textAlign: TextAlign.center, style: TextStyle(color: Vg.slate500)),
      const SizedBox(height: 32),

      // PPG / HRV
      if (f.wantPpg) ...[
        Opacity(
          opacity: f.bStep == BaselineStep.ppg ? 1.0 : 0.4,
          child: VgCard(
            title: 'Langkah $ppgNo: Rekam Detak Jantung',
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text(
                  'Taruh kacamata di meja datar dan biarkan diam. Tempelkan ujung jari telunjuk pada sensor di temple '
                  '(cukup menempel, jangan menekan kuat). Jangan menggeser jari dan jangan mengetuk meja.',
                  style: TextStyle(fontSize: 13, color: Vg.slate500)),
              const SizedBox(height: 8),
              Text(
                  'Window ${f.bWindowsDone}/$baselineWindowCount selesai · ${f.bWindowsValid} valid '
                  '(minimal $baselineMinValid) · ${f.contact ? 'jari terdeteksi' : 'jari belum terdeteksi'}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Vg.slate500)),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: ((f.bWindowsDone + f.winProgress) / baselineWindowCount).clamp(0.0, 1.0),
                  minHeight: 8,
                  backgroundColor: Vg.slate100,
                  valueColor: const AlwaysStoppedAnimation(Vg.tabActive),
                ),
              ),
              if (f.bStep == BaselineStep.ppg && f.note != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('✕ ${f.note}', style: const TextStyle(fontSize: 12, color: Vg.red)),
                ),
              const SizedBox(height: 12),
              Oscilloscope(engine: c.ppgEngine, live: s.live && f.bStep == BaselineStep.ppg),
            ]),
          ),
        ),
        const SizedBox(height: 16),
      ],

      // Posture / IMU
      if (f.wantImu)
        Opacity(
          opacity: f.bStep == BaselineStep.posture ? 1.0 : 0.4,
          child: VgCard(
            title: 'Langkah $imuNo: Kalibrasi Postur',
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Pakai kacamata, duduk tegak menghadap monitor, dan jaga kepala lurus.',
                  style: TextStyle(fontSize: 13, color: Vg.slate500)),
              const SizedBox(height: 12),
              if (f.bStep != BaselineStep.posture)
                const Text('Menunggu langkah sebelumnya selesai…', style: TextStyle(fontSize: 12, color: Vg.slate400))
              else if (!f.postureCapturing)
                OutlinedButton(
                  onPressed: () => c.startPostureCapture(),
                  child: Text('Mulai Tangkap Postur ($postureCaptureSec detik)'),
                )
              else ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: f.postureProgress,
                    minHeight: 8,
                    backgroundColor: Vg.slate100,
                    valueColor: const AlwaysStoppedAnimation(Vg.tabActive),
                  ),
                ),
                const SizedBox(height: 8),
                const Text('Menahan posisi…', style: TextStyle(fontSize: 12, color: Vg.slate500)),
              ],
              if (f.bStep == BaselineStep.posture && f.note != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('✕ ${f.note}', style: const TextStyle(fontSize: 12, color: Vg.red)),
                ),
            ]),
          ),
        ),
      const SizedBox(height: 32),

      TextButton(
        onPressed: c.disconnectBle,
        child: const Text('Batalkan & putuskan', style: TextStyle(color: Vg.slate500)),
      ),
      if (f.bStep == BaselineStep.saving)
        const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
          SizedBox(width: 10),
          Text('Menyimpan baseline…', style: TextStyle(fontWeight: FontWeight.w600, color: Vg.slate500)),
        ]),
    ]);
  }
}
