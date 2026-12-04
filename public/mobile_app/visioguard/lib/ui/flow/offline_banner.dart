import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../logic/sensors_controller.dart';

class OfflineBanner extends ConsumerWidget {
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sensorsProvider);
    if (!s.offline) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      color: Vg.amber,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: SafeArea(
        bottom: false,
        child: Row(children: [
          const Icon(Icons.bluetooth_disabled, color: Colors.white),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Koneksi Terputus', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
              Text(
                s.reconnecting
                    ? 'Mencoba menyambungkan kembali... (${s.reconnectLeftSec}d)'
                    : 'Pencarian ulang otomatis gagal. Sentuh "Hubungkan BLE" untuk mencari ulang secara manual.',
                style: const TextStyle(color: Colors.white, fontSize: 12),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}