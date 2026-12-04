import 'package:flutter/material.dart';
import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../logic/session_summary.dart';

void showSessionSummaryDialog(BuildContext context, SessionSummary? summary) {
  if (summary == null) return;
  
  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Sesi Berakhir', style: TextStyle(fontWeight: FontWeight.w800)),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Ringkasan sesi kerja Anda:', style: TextStyle(color: Vg.slate500)),
        const SizedBox(height: 16),
        _row('Durasi Sesi', formatDuration(summary.duration.inSeconds)),
        _row('Waktu Kerja (Timer_D)', formatDuration(summary.workSeconds)),
        _row('Pemeriksaan', '${summary.checks.length} kali'),
        _row('Tanda Kelelahan', '${summary.fatigueCount} terdeteksi',
            alert: summary.fatigueCount > 0),
      ]),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(ctx),
          style: FilledButton.styleFrom(backgroundColor: Vg.tabActive),
          child: const Text('Tutup'),
        ),
      ],
    ),
  );
}

Widget _row(String label, String value, {bool alert = false}) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
      Text(label, style: const TextStyle(fontSize: 13, color: Vg.slate500)),
      Text(value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: alert ? Vg.red : Vg.text)),
    ]),
  );
}
