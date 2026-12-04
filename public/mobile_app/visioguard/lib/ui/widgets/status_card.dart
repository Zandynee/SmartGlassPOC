import 'package:flutter/material.dart';
import '../../ble/glasses_link.dart';
import '../../core/theme.dart';
import 'vg_card.dart';

class StatusCard extends StatelessWidget {
  final bool connected, simulating;
  final GlassesState glassesState;
  
  const StatusCard({
    super.key, 
    required this.connected, 
    required this.simulating,
    required this.glassesState,
  });

  @override
  Widget build(BuildContext context) {
    final label = connected ? 'Terhubung' : simulating ? 'Simulasi' : 'Tidak terhubung';
    final color = connected ? Vg.green : simulating ? Vg.amber : Vg.slate500;
    final dot = connected ? const Color(0xFF22C55E) : simulating ? const Color(0xFFFBBF24) : Vg.slate400;

    String stateLabel = '—';
    if (connected || simulating) {
      stateLabel = switch (glassesState) {
        GlassesState.baselineCreation => 'Membuat Baseline',
        GlassesState.workMode => 'Mode Kerja',
        GlassesState.checkMode => 'Pemeriksaan Kelelahan',
        GlassesState.unknown => 'Menunggu Status...',
      };
    }

    return VgCard(
      title: 'Status Koneksi',
      dot: dot,
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: color)),
            const SizedBox(height: 2),
            const Text('VisioGuard', style: TextStyle(color: Vg.slate500, fontSize: 13)),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: Vg.slate100,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              stateLabel,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Vg.slate500),
            ),
          ),
          const SizedBox(height: 4),
          const Text('Mode Perangkat', style: TextStyle(fontSize: 11, color: Vg.slate400)),
        ]),
      ]),
    );
  }
}