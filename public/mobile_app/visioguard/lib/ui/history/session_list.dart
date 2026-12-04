// "Log Harian": sessions in the selected range, grouped by day.

import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../data/history_models.dart';
import '../../logic/history_utils.dart';
import '../widgets/vg_card.dart';
import 'session_detail_page.dart';

class SessionList extends StatelessWidget {
  final List<SessionRow> sessions;
  final Map<int, ReadingsHistory> histories;
  final bool loading;
  const SessionList({super.key, required this.sessions, required this.histories, required this.loading});

  @override
  Widget build(BuildContext context) {
    // group by day (sessions are already newest-first)
    final groups = <(String, String, List<SessionRow>)>[];
    for (final s in sessions) {
      final key = dayKey(s.startedAt);
      if (groups.isEmpty || groups.last.$1 != key) {
        groups.add((key, formatDayHeading(s.startedAt), <SessionRow>[]));
      }
      groups.last.$3.add(s);
    }

    return VgCard(
      title: 'Log Harian',
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        decoration: BoxDecoration(color: Vg.blueSoft, borderRadius: BorderRadius.circular(12)),
        child: Text('${sessions.length} sesi',
            style: const TextStyle(color: Vg.tabActive, fontSize: 12, fontWeight: FontWeight.w700)),
      ),
      child: sessions.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(loading ? 'Memuat sesi…' : 'Tidak ada sesi pada rentang ini.',
                  style: const TextStyle(color: Vg.slate500)),
            )
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final g in groups) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 6),
                  child: Text(g.$2.toUpperCase(),
                      style: const TextStyle(
                          fontSize: 11, fontWeight: FontWeight.w700, color: Vg.slate400, letterSpacing: 0.4)),
                ),
                for (final s in g.$3) _row(context, s),
              ],
            ]),
    );
  }

  Widget _row(BuildContext context, SessionRow s) {
    final h = histories[s.id];
    final stats = h != null ? summarizeHistory(h) : null;
    final sim = isSimMode(s.mode);
    final now = DateTime.now().millisecondsSinceEpoch;
    final dur = formatDurationMs((s.endedAt ?? now) - s.startedAt);
    final hr = stats?['hr'];

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => SessionDetailPage(sessionId: s.id)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(children: [
          Container(
            width: 40, height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: sim ? const Color(0xFFFEF3C7) : Vg.blueSoft,
            ),
            child: Icon(sim ? Icons.play_arrow_rounded : Icons.bluetooth,
                size: 20, color: sim ? Vg.amber : Vg.tabActive),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(
                  child: Text('Sesi #${s.id} · ${modeLabel(s.mode)}',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                ),
                if (s.running)
                  Container(
                    margin: const EdgeInsets.only(left: 8),
                    width: 8, height: 8,
                    decoration: const BoxDecoration(color: Color(0xFF22C55E), shape: BoxShape.circle),
                  ),
              ]),
              Text(
                '${fmtClock(s.startedAt)} · ${s.running ? 'aktif $dur' : dur}'
                '${hr != null ? ' · ${formatValue(hr, 0)} bpm' : ''}${stats == null ? ' · …' : ''}',
                style: const TextStyle(fontSize: 12, color: Vg.slate500),
              ),
            ]),
          ),
          const Icon(Icons.chevron_right, color: Vg.slate400),
        ]),
      ),
    );
  }
}
