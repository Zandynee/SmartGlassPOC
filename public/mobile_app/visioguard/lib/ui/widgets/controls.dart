// Connection / simulation controls. `connecting` shows a spinner + notice while
// the BLE scan (~8 s) runs and locks the other buttons.

import 'package:flutter/material.dart';
import '../../core/theme.dart';

class Controls extends StatelessWidget {
  final bool connected, simulating, connecting;
  final String? bleError;
  final VoidCallback onToggleConnection, onToggleSimulation, onReset;

  const Controls({
    super.key,
    required this.connected,
    required this.simulating,
    required this.connecting,
    required this.bleError,
    required this.onToggleConnection,
    required this.onToggleSimulation,
    required this.onReset,
  });

  ButtonStyle _pill() => OutlinedButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: Vg.tabActive,
        side: const BorderSide(color: Vg.pillBorder),
        shape: const StadiumBorder(),
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
      );

  Widget _spinner() => const SizedBox(
      width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Vg.tabActive));

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (connecting)
        Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFFF3F8FF),
            border: Border.all(color: Vg.pillBorder),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(children: [
            _spinner(),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Mencari VisioGuard… pastikan kacamata menyala dan dekat ponsel (hingga ±8 detik).',
                style: TextStyle(fontSize: 12, color: Vg.tabActive),
              ),
            ),
          ]),
        ),
      if (bleError != null && !connecting)
        Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFFFEF2F2),
            border: Border.all(color: const Color(0xFFFCA5A5)),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text('✕ $bleError', style: const TextStyle(fontSize: 12, color: Vg.red)),
        ),
      Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton.icon(
          style: _pill().copyWith(
              foregroundColor: WidgetStatePropertyAll(connected ? Vg.green : Vg.tabActive)),
          onPressed: connecting ? null : onToggleConnection,
          icon: connecting
              ? _spinner()
              : Icon(Icons.circle, size: 10, color: connected ? Vg.green : Vg.slate400),
          label: Text(connecting ? 'Menghubungkan…' : connected ? 'Putuskan BLE' : 'Hubungkan BLE'),
        ),
        OutlinedButton(
          style: _pill().copyWith(
              foregroundColor: WidgetStatePropertyAll(simulating ? Vg.amber : Vg.tabActive)),
          onPressed: (connected || connecting) ? null : onToggleSimulation,
          child: Text(simulating ? '⏹ Berhenti' : '▶ Simulasi'),
        ),
        OutlinedButton(
          style: _pill().copyWith(foregroundColor: const WidgetStatePropertyAll(Vg.slate500)),
          onPressed: connecting ? null : onReset,
          child: const Text('↺ Reset'),
        ),
      ]),
    ]);
  }
}
