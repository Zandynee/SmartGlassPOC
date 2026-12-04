import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../logic/sensors_controller.dart';
import 'widgets/calibration_card.dart';
import 'widgets/controls.dart';
import 'widgets/imu_card.dart';
import 'widgets/fatigue_card.dart';
import 'widgets/status_card.dart';
import 'widgets/tof_card.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sensorsProvider);
    final c = ref.read(sensorsProvider.notifier);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('Beranda', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
        const SizedBox(height: 2),
        const Text('Pantauan langsung sensor VisioGuard.', style: TextStyle(color: Vg.slate500)),
        const SizedBox(height: 12),
        Controls(
          connected: s.connected,
          simulating: s.simulating,
          connecting: s.isConnecting,
          bleError: s.bleError,
          onToggleConnection: c.toggleConnection,
          onToggleSimulation: c.toggleSimulation,
          onReset: c.reset,
        ),
        const SizedBox(height: 16),
        StatusCard(connected: s.connected, simulating: s.simulating, glassesState: s.glasses),
        const SizedBox(height: 12),
        TofCard(tof: s.tof, live: s.live, safeSeconds: s.safeSeconds),
        const SizedBox(height: 12),
        CalibrationCard(
          live: s.live,
          posture: s.posture,
          baseline: s.baseline,
        ),
        const SizedBox(height: 12),
        FatigueCard(flow: s.flow, live: s.live, onCheck: c.acceptCheckPrompt),
        const SizedBox(height: 12),
        ImuCard(pitch: s.pitch, fhpStatus: s.imu.fhpStatus, posture: s.posture, baseline: s.baseline, live: s.live),
        const SizedBox(height: 24),
      ],
    );
  }
}