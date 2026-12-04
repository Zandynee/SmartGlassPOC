// "Data Riwayat" tab: filters → line chart → summary cards → Log Harian.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme.dart';
import '../../logic/history_controller.dart';
import '../../logic/history_utils.dart';
import '../widgets/vg_card.dart';
import 'history_chart.dart';
import 'session_list.dart';
import 'summary_cards.dart';

/// Active metrics grouped by measurement unit, keeping the order of [kMetrics].
/// Metrics that share a unit share a chart; different units never do.
List<List<MetricDef>> _groupByUnit(List<MetricDef> active) {
  final groups = <String, List<MetricDef>>{};
  for (final m in active) {
    groups.putIfAbsent(m.unit, () => []).add(m);
  }
  return groups.values.toList();
}

class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});

  Future<void> _pickCustom(BuildContext context, WidgetRef ref, HistoryState s) async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: DateTimeRange(
        start: DateTime.fromMillisecondsSinceEpoch(s.customFrom),
        end: DateTime.fromMillisecondsSinceEpoch(s.customTo),
      ),
    );
    if (picked != null) {
      ref.read(historyProvider.notifier).setCustom(
            picked.start.millisecondsSinceEpoch,
            picked.end.millisecondsSinceEpoch,
          );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(historyProvider);
    final v = ref.watch(historyViewProvider);
    final c = ref.read(historyProvider.notifier);

    final currentMode = v.modeOptions.firstWhere(
      (o) => o.value == s.mode,
      orElse: () => v.modeOptions.first,
    );

    return RefreshIndicator(
      onRefresh: c.refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          // ── title ──
          Row(children: [
            const Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Data Riwayat', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
                SizedBox(height: 2),
                Text('Tren sensor VisioGuard dari sesi yang sudah direkam.',
                    style: TextStyle(color: Vg.slate500, fontSize: 13)),
              ]),
            ),
            s.loading
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                  )
                : IconButton(
                    tooltip: 'Segarkan',
                    icon: const Icon(Icons.refresh_rounded, color: Vg.tabActive),
                    onPressed: c.refresh,
                  ),
          ]),
          const SizedBox(height: 12),

          // ── timeframe ──
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final t in Timeframe.values)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(t.label),
                    selected: s.timeframe == t,
                    showCheckmark: false,
                    selectedColor: Vg.tabActive,
                    backgroundColor: Colors.white,
                    side: const BorderSide(color: Vg.pillBorder),
                    labelStyle: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: s.timeframe == t ? Colors.white : Vg.slate500,
                    ),
                    shape: const StadiumBorder(),
                    onSelected: (_) => c.setTimeframe(t),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 10),

          // ── date range + mode filter ──
          Row(children: [
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: Vg.pillBorder),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Periode sebelumnya',
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () => c.shift(-1),
                ),
                InkWell(
                  onTap: s.timeframe == Timeframe.custom ? () => _pickCustom(context, ref, s) : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(formatRangeLabel(s.timeframe, v.range),
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Periode berikutnya',
                  icon: const Icon(Icons.chevron_right),
                  onPressed: v.canNext ? () => c.shift(1) : null,
                ),
              ]),
            ),
            const Spacer(),
            TextButton(onPressed: c.goNow, child: const Text('Sekarang')),
          ]),
          if (s.timeframe == Timeframe.custom)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => _pickCustom(context, ref, s),
                icon: const Icon(Icons.date_range, size: 18),
                label: const Text('Pilih tanggal'),
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: PopupMenuButton<String>(
              tooltip: 'Filter sumber sesi',
              onSelected: c.setMode,
              itemBuilder: (_) => [
                for (final o in v.modeOptions)
                  CheckedPopupMenuItem(value: o.value, checked: o.value == s.mode, child: Text(o.label)),
              ],
              child: Chip(
                avatar: const Icon(Icons.filter_list, size: 16, color: Vg.slate500),
                label: Text(s.mode == 'all' ? 'Filter Data' : 'Filter Data: ${currentMode.label}'),
                backgroundColor: Colors.white,
                side: const BorderSide(color: Vg.pillBorder),
                shape: const StadiumBorder(),
              ),
            ),
          ),
          const SizedBox(height: 6),

          // ── metric toggles ──
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final m in kMetrics)
              FilterChip(
                label: Text(m.label),
                selected: s.activeIds.contains(m.id),
                showCheckmark: false,
                avatar: CircleAvatar(radius: 5, backgroundColor: m.color),
                backgroundColor: Colors.white.withAlpha(160),
                selectedColor: Colors.white,
                side: BorderSide(color: s.activeIds.contains(m.id) ? m.color : Colors.transparent, width: 2),
                shape: const StadiumBorder(),
                labelStyle: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: s.activeIds.contains(m.id) ? Vg.text : Vg.slate500,
                ),
                onSelected: (_) => c.toggleMetric(m.id),
              ),
          ]),
          const SizedBox(height: 12),

          if (s.error != null)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                border: Border.all(color: const Color(0xFFFCA5A5)),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text('✕ Gagal memuat riwayat: ${s.error}', style: const TextStyle(color: Vg.red, fontSize: 12)),
            ),

          // ── charts: one per measurement unit (each with its own y-axis, zones, tooltip) ──
          for (final g in _groupByUnit(v.activeMetrics)) ...[
            VgCard(
              title: g.length == 1 ? '${g.first.label} (${g.first.unit})' : 'Grafik Tren (${g.first.unit})',
              dot: g.first.color,
              child: HistoryChart(
                points: v.points,
                unit: v.unit,
                metrics: g,
                loading: s.loading,
                height: 240,
              ),
            ),
            const SizedBox(height: 12),
          ],

          SummaryCards(summary: v.summary),
          const SizedBox(height: 12),

          SessionList(sessions: v.sessions, histories: s.histories, loading: s.loading),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
