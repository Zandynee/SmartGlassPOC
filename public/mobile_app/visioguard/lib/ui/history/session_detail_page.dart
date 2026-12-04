// Detail of one recorded session: summary averages, raw readings tables,
// delete. (CSV export is not ported yet — see README.)

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme.dart';
import '../../data/history_models.dart';
import '../../logic/history_controller.dart';
import '../../logic/history_utils.dart';

const _maxRows = 200; // keep the widget tree light for very long sessions

class SessionDetailPage extends ConsumerStatefulWidget {
  final int sessionId;
  const SessionDetailPage({super.key, required this.sessionId});

  @override
  ConsumerState<SessionDetailPage> createState() => _SessionDetailPageState();
}

class _SessionDetailPageState extends ConsumerState<SessionDetailPage> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(historyProvider.notifier).ensureLoaded(widget.sessionId));
  }

  Future<void> _delete(SessionRow s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus sesi'),
        content: Text(
          'Hapus sesi #${s.id} beserta seluruh datanya? Tindakan ini tidak bisa dibatalkan.'
          '${s.running ? '\n\nSesi ini ditandai masih berjalan. Hentikan dulu jika masih merekam.' : ''}',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus', style: TextStyle(color: Vg.red)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await ref.read(historyProvider.notifier).deleteSession(s.id);
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Sesi #${s.id} dihapus')));
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Gagal menghapus: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = ref.watch(historyProvider);
    SessionRow? s;
    for (final x in st.allSessions) {
      if (x.id == widget.sessionId) s = x;
    }
    final h = st.histories[widget.sessionId];

    if (s == null) {
      return Scaffold(appBar: AppBar(title: const Text('Sesi')), body: const Center(child: Text('Sesi tidak ditemukan.')));
    }
    final session = s;
    final stats = h != null ? summarizeHistory(h) : null;
    final end = session.endedAt ?? DateTime.now().millisecondsSinceEpoch;

    return Scaffold(
      appBar: AppBar(
        title: Text('Sesi #${session.id}'),
        actions: [
          IconButton(
            tooltip: 'Hapus sesi',
            icon: const Icon(Icons.delete_outline, color: Vg.red),
            onPressed: _busy ? null : () => _delete(session),
          ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text('${modeLabel(session.mode)}${session.running ? ' · Berjalan' : ''}',
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(
          '${formatDayHeading(session.startedAt)} · ${fmtClock(session.startedAt)}'
          '${session.endedAt != null ? ' – ${fmtClock(session.endedAt!)}' : ''} · '
          '${formatDurationMs(end - session.startedAt)}',
          style: const TextStyle(color: Vg.slate500, fontSize: 13),
        ),
        const SizedBox(height: 14),
        LayoutBuilder(builder: (context, c) {
          final w = (c.maxWidth - 10) / 2;
          return Wrap(spacing: 10, runSpacing: 10, children: [
            for (final m in kMetrics)
              SizedBox(
                width: w,
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Vg.border),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Container(width: 8, height: 8, decoration: BoxDecoration(color: m.color, shape: BoxShape.circle)),
                      const SizedBox(width: 6),
                      Text(m.label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Vg.slate500)),
                    ]),
                    const SizedBox(height: 4),
                    Text(
                      stats != null ? '${formatValue(stats[m.id], m.decimals)} ${m.unit}' : '…',
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                    ),
                  ]),
                ),
              ),
          ]);
        }),
        const SizedBox(height: 16),
        if (h == null)
          const Text('Memuat data sesi…', style: TextStyle(color: Vg.slate500))
        else ...[
          _ReadingsTable(
            title: 'IMU',
            rows: h.imu,
            cols: [
              _Col('waktu', (r) => _time(r['t'])),
              _Col('roll', (r) => _f(r['roll'], 1)),
              _Col('pitch', (r) => _f(r['pitch'], 1)),
              _Col('yaw', (r) => _f(r['yaw'], 1)),
              _Col('fhp', (r) => '${r['fhp_status'] ?? ''}', w: 110),
            ],
          ),
          _ReadingsTable(
            title: 'PPG',
            rows: h.ppg,
            cols: [
              _Col('waktu', (r) => _time(r['t'])),
              _Col('bpm', (r) => _f(r['hr_bpm'], 1)),
              _Col('lelah', (r) => _f(r['fatigue_index'], 0)),
              _Col('status', (r) => '${r['fatigue_status'] ?? ''}', w: 100),
            ],
          ),
          _ReadingsTable(
            title: 'ToF',
            rows: h.tof,
            cols: [
              _Col('waktu', (r) => _time(r['t'])),
              _Col('cm', (r) => _f(r['distance_cm'], 1)),
              _Col('status', (r) => '${r['status'] ?? ''}', w: 90),
            ],
          ),
        ],
        const SizedBox(height: 24),
      ]),
    );
  }
}

String _time(Object? t) => t is num ? fmtClockSec(t.toInt()) : '—';
String _f(Object? v, int d) => v is num ? v.toStringAsFixed(d) : '—';

class _Col {
  final String label;
  final String Function(DbRow) cell;
  final double w;
  const _Col(this.label, this.cell, {this.w = 72});
}

class _ReadingsTable extends StatelessWidget {
  final String title;
  final List<DbRow> rows;
  final List<_Col> cols;
  const _ReadingsTable({required this.title, required this.rows, required this.cols});

  @override
  Widget build(BuildContext context) {
    final shown = rows.length > _maxRows ? rows.sublist(0, _maxRows) : rows;
    const mono = TextStyle(fontSize: 11, fontFamily: 'monospace');

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text.rich(TextSpan(children: [
          TextSpan(text: title, style: const TextStyle(fontWeight: FontWeight.w700)),
          TextSpan(text: ' · ${rows.length} baris', style: const TextStyle(color: Vg.slate400, fontSize: 12)),
        ])),
        const SizedBox(height: 6),
        if (rows.isEmpty)
          const Text('Tidak ada data.', style: TextStyle(fontSize: 12, color: Vg.slate400))
        else
          Container(
            height: 240,
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: Vg.border),
              borderRadius: BorderRadius.circular(12),
            ),
            clipBehavior: Clip.antiAlias,
            child: SingleChildScrollView(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Table(
                  columnWidths: {for (var i = 0; i < cols.length; i++) i: FixedColumnWidth(cols[i].w)},
                  children: [
                    TableRow(
                      decoration: const BoxDecoration(color: Vg.blueSoft),
                      children: [
                        for (final c in cols)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                            child: Text(c.label, style: mono.copyWith(fontWeight: FontWeight.w700)),
                          ),
                      ],
                    ),
                    for (final r in shown)
                      TableRow(
                        decoration: const BoxDecoration(border: Border(top: BorderSide(color: Vg.slate100))),
                        children: [
                          for (final c in cols)
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                              child: Text(c.cell(r), style: mono),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        if (rows.length > _maxRows)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Menampilkan $_maxRows dari ${rows.length} baris.',
                style: const TextStyle(fontSize: 11, color: Vg.slate400)),
          ),
      ]),
    );
  }
}
