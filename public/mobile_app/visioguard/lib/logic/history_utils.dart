// Dart port of utils/history.js: ranges, buckets, aggregation, formatting.
// Pure logic — no Flutter widgets, no database.

import 'dart:math' as math;
import 'package:flutter/painting.dart' show Color;
import '../data/history_models.dart';

const kMin = 60000;
const kHour = 60 * kMin;
const kDay = 24 * kHour;

// ── Timeframes ──────────────────────────────
enum Timeframe {
  day('Hari'),
  week('Minggu'),
  month('Bulan'),
  year('Tahun'),
  custom('Kustom');

  final String label;
  const Timeframe(this.label);
}

// ── Metrics ─────────────────────────────────
class Zone {
  final double from, to;
  final Color color;
  final String label;
  const Zone(this.from, this.to, this.color, this.label);
}

class MetricDef {
  final String id, label, unit, table;
  final Color color;
  final int decimals;
  final double domainLo, domainHi;
  final double? Function(DbRow) pick; // null = row carries no usable value
  final List<Zone> zones;
  MetricDef({
    required this.id,
    required this.label,
    required this.unit,
    required this.table,
    required this.color,
    required this.decimals,
    required this.domainLo,
    required this.domainHi,
    required this.pick,
    required this.zones,
  });
}

double? _num(Object? v) => v is num ? v.toDouble() : null;

final List<MetricDef> kMetrics = [
  MetricDef(
    id: 'hr', label: 'Detak Jantung', unit: 'bpm', table: 'ppg',
    color: const Color(0xFFE5484D), decimals: 0, domainLo: 40, domainHi: 140,
    pick: (r) {
      final v = _num(r['hr_bpm']);
      return (v != null && v.isFinite && v > 0) ? v : null; // 0 = undetectable
    },
    zones: const [Zone(60, 100, Color(0xFF22C55E), 'Normal (60–100 bpm)')],
  ),
  MetricDef(
    id: 'fatigue', label: 'Penurunan RMSSD', unit: '/100', table: 'ppg',
    color: const Color(0xFF8B5CF6), decimals: 0, domainLo: 0, domainHi: 100,
    pick: (r) {
      final v = _num(r['fatigue_index']);
      if (v == null || !v.isFinite || r['fatigue_status'] == 'UNKNOWN') return null;
      return v.clamp(0.0, 100.0).toDouble();
    },
    zones: const [
      Zone(0, 20, Color(0xFF22C55E), 'Stabil (< 20)'),
      Zone(20, 100, Color(0xFFEF4444), 'HRV turun (≥ 20)'),
    ],
  ),
  // Inside logic/history_utils.dart

  MetricDef(
    id: 'distance', label: 'Jarak Layar', unit: 'cm', table: 'tof',
    color: const Color(0xFF3A8DFF), decimals: 1, domainLo: 0, domainHi: 80,
    pick: (r) {
      final v = _num(r['distance_cm']);
      if (v == null || !v.isFinite || v < 0) return null;
      
      final st = r['status'];
      // Accept TOO_CLOSE and OUT_OF_RANGE as valid data points; drop only faults.
      if (st == 'SENSOR_ERROR') return null; 
      
      return v;
    },
    zones: const [
      Zone(0, 40, Color(0xFFEF4444), 'Terlalu dekat (< 40 cm)'),
      Zone(40, 80, Color(0xFF22C55E), 'Jarak aman (≥ 40 cm)'),
    ],
  ),
  MetricDef(
    id: 'posture', label: 'Postur', unit: '%', table: 'imu',
    color: const Color(0xFF0D9488), decimals: 0, domainLo: 0, domainHi: 100,
    // value = % of readings with good posture (0 = poor, 100 = ok)
    pick: (r) {
      final f = r['fhp_status'];
      if (f is! String || f.isEmpty || f == 'UNKNOWN' || f == 'SENSOR_ERROR') return null;
      // session_repo stores NORMAL | WARNING | CRITICAL (older rows may say POOR_POSTURE)
      return (f == 'WARNING' || f == 'CRITICAL' || f == 'POOR_POSTURE') ? 0.0 : 100.0;
    },
    zones: const [
      Zone(0, 50, Color(0xFFEF4444), 'Buruk (< 50%)'),
      Zone(50, 80, Color(0xFFF59E0B), 'Cukup (50–80%)'),
      Zone(80, 100, Color(0xFF22C55E), 'Baik (≥ 80%)'),
    ],
  ),
];

final Map<String, MetricDef> kMetricById = {for (final m in kMetrics) m.id: m};

List<DbRow> rowsFor(ReadingsHistory h, String table) =>
    table == 'imu' ? h.imu : table == 'ppg' ? h.ppg : h.tof;

// ── Date ranges ─────────────────────────────
class TimeRange {
  final int start, end; // [start, end) in ms
  const TimeRange(this.start, this.end);
}

DateTime _dt(int ms) => DateTime.fromMillisecondsSinceEpoch(ms);

int startOfDayMs(int t) {
  final d = _dt(t);
  return DateTime(d.year, d.month, d.day).millisecondsSinceEpoch;
}

int startOfTodayMs() => startOfDayMs(DateTime.now().millisecondsSinceEpoch);

int addDaysMs(int t, int n) {
  final d = _dt(t);
  return DateTime(d.year, d.month, d.day + n, d.hour, d.minute, d.second, d.millisecond)
      .millisecondsSinceEpoch;
}

// Monday-first weeks
int _startOfWeek(int t) {
  final d = _dt(startOfDayMs(t));
  return DateTime(d.year, d.month, d.day - (d.weekday - 1)).millisecondsSinceEpoch;
}

TimeRange getRange(Timeframe tf, int anchor, int customFrom, int customTo) {
  final a = _dt(anchor);
  switch (tf) {
    case Timeframe.day:
      final s = startOfDayMs(anchor);
      return TimeRange(s, addDaysMs(s, 1));
    case Timeframe.week:
      final s = _startOfWeek(anchor);
      return TimeRange(s, addDaysMs(s, 7));
    case Timeframe.month:
      return TimeRange(DateTime(a.year, a.month, 1).millisecondsSinceEpoch,
          DateTime(a.year, a.month + 1, 1).millisecondsSinceEpoch);
    case Timeframe.year:
      return TimeRange(DateTime(a.year, 1, 1).millisecondsSinceEpoch,
          DateTime(a.year + 1, 1, 1).millisecondsSinceEpoch);
    case Timeframe.custom:
      var from = startOfDayMs(customFrom);
      var to = startOfDayMs(customTo);
      if (to < from) {
        final tmp = from;
        from = to;
        to = tmp;
      }
      return TimeRange(from, addDaysMs(to, 1));
  }
}

int shiftAnchor(Timeframe tf, int anchor, int dir) {
  final d = _dt(anchor);
  switch (tf) {
    case Timeframe.day:
      return addDaysMs(anchor, dir);
    case Timeframe.week:
      return addDaysMs(anchor, 7 * dir);
    case Timeframe.month:
      return DateTime(d.year, d.month + dir, 1, d.hour, d.minute).millisecondsSinceEpoch;
    case Timeframe.year:
      return DateTime(d.year + dir, 1, 1, d.hour, d.minute).millisecondsSinceEpoch;
    case Timeframe.custom:
      return anchor;
  }
}

/// Custom range jumps by its own length.
(int, int) shiftCustom(int from, int to, int dir) {
  final span = math.max(1, ((startOfDayMs(to) - startOfDayMs(from)) / kDay).round() + 1);
  return (addDaysMs(startOfDayMs(from), span * dir), addDaysMs(startOfDayMs(to), span * dir));
}

// ── Buckets ─────────────────────────────────
enum BucketUnit { min15, hour, day, month }

class Bucket {
  final int t0, t1;
  const Bucket(this.t0, this.t1);
}

BucketUnit pickUnit(int start, int end) {
  final span = end - start;
  if (span <= 1.5 * kDay) return BucketUnit.min15;
  if (span <= 8.5 * kDay) return BucketUnit.hour;
  if (span <= 100 * kDay) return BucketUnit.day;
  return BucketUnit.month;
}

int _alignStart(BucketUnit u, int t) {
  final d = _dt(t);
  switch (u) {
    case BucketUnit.min15:
      return DateTime(d.year, d.month, d.day, d.hour, (d.minute ~/ 15) * 15).millisecondsSinceEpoch;
    case BucketUnit.hour:
      return DateTime(d.year, d.month, d.day, d.hour).millisecondsSinceEpoch;
    case BucketUnit.day:
      return DateTime(d.year, d.month, d.day).millisecondsSinceEpoch;
    case BucketUnit.month:
      return DateTime(d.year, d.month, 1).millisecondsSinceEpoch;
  }
}

int _nextBoundary(BucketUnit u, int t) {
  final d = _dt(t);
  switch (u) {
    case BucketUnit.min15:
      return t + 15 * kMin;
    case BucketUnit.hour:
      return t + kHour;
    case BucketUnit.day:
      return DateTime(d.year, d.month, d.day + 1).millisecondsSinceEpoch;
    case BucketUnit.month:
      return DateTime(d.year, d.month + 1, 1).millisecondsSinceEpoch;
  }
}

({BucketUnit unit, List<Bucket> buckets}) makeBuckets(int start, int end) {
  final unit = pickUnit(start, end);
  final buckets = <Bucket>[];
  var t = _alignStart(unit, start);
  var guard = 0;
  while (t < end && guard++ < 5000) {
    final n = _nextBoundary(unit, t);
    buckets.add(Bucket(t, n));
    t = n;
  }
  return (unit: unit, buckets: buckets);
}

int _bucketIndex(List<Bucket> b, int t) {
  var lo = 0, hi = b.length - 1;
  while (lo <= hi) {
    final mid = (lo + hi) >> 1;
    if (t < b[mid].t0) {
      hi = mid - 1;
    } else if (t >= b[mid].t1) {
      lo = mid + 1;
    } else {
      return mid;
    }
  }
  return -1;
}

// ── Aggregation ─────────────────────────────
class AggPoint {
  final int t0, t1;
  final Map<String, double?> values;
  final Map<String, int> counts;
  const AggPoint(this.t0, this.t1, this.values, this.counts);
}

class MetricSummary {
  final double? avg;
  final int count;
  const MetricSummary(this.avg, this.count);
}

({List<AggPoint> points, Map<String, MetricSummary> summary}) aggregate(
  List<Bucket> buckets,
  List<ReadingsHistory?> histories,
  TimeRange range,
) {
  final n = buckets.length;
  final sums = {for (final m in kMetrics) m.id: List<double>.filled(n, 0)};
  final cnts = {for (final m in kMetrics) m.id: List<int>.filled(n, 0)};
  final totSum = {for (final m in kMetrics) m.id: 0.0};
  final totCnt = {for (final m in kMetrics) m.id: 0};

  for (final h in histories) {
    if (h == null) continue;
    for (final m in kMetrics) {
      for (final r in rowsFor(h, m.table)) {
        final t = (r['t'] as num?)?.toInt();
        if (t == null || t < range.start || t >= range.end) continue;
        final v = m.pick(r);
        if (v == null) continue;
        final i = _bucketIndex(buckets, t);
        if (i < 0) continue;
        sums[m.id]![i] += v;
        cnts[m.id]![i] += 1;
        totSum[m.id] = totSum[m.id]! + v;
        totCnt[m.id] = totCnt[m.id]! + 1;
      }
    }
  }

  final points = <AggPoint>[];
  for (var i = 0; i < n; i++) {
    final values = <String, double?>{};
    final counts = <String, int>{};
    for (final m in kMetrics) {
      final c = cnts[m.id]![i];
      counts[m.id] = c;
      values[m.id] = c > 0 ? sums[m.id]![i] / c : null;
    }
    points.add(AggPoint(buckets[i].t0, buckets[i].t1, values, counts));
  }

  final summary = {
    for (final m in kMetrics)
      m.id: MetricSummary(
        totCnt[m.id]! > 0 ? totSum[m.id]! / totCnt[m.id]! : null,
        totCnt[m.id]!,
      ),
  };
  return (points: points, summary: summary);
}

/// Averages for one session (no range clipping).
Map<String, double?> summarizeHistory(ReadingsHistory h) {
  final out = <String, double?>{};
  for (final m in kMetrics) {
    var sum = 0.0;
    var cnt = 0;
    for (final r in rowsFor(h, m.table)) {
      final v = m.pick(r);
      if (v != null) {
        sum += v;
        cnt++;
      }
    }
    out[m.id] = cnt > 0 ? sum / cnt : null;
  }
  return out;
}

/// Sessions that touch [range.start, range.end). Running sessions end "now".
bool overlapsRange(SessionRow s, TimeRange r, int now) {
  final end = s.endedAt ?? now;
  return s.startedAt < r.end && end >= r.start;
}

// ── Axis helpers ────────────────────────────
List<double> niceTicks(double min, double max, [int target = 5]) {
  final span = (max - min) == 0 ? 1.0 : (max - min);
  final raw = span / target;
  final pow10 = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
  final f = raw / pow10;
  final step = (f <= 1 ? 1 : f <= 2 ? 2 : f <= 5 ? 5 : 10) * pow10;
  final ticks = <double>[];
  for (var v = (min / step).ceil() * step; v <= max + 1e-9; v += step) {
    ticks.add(double.parse(v.toStringAsFixed(10)));
  }
  return ticks;
}

/// Default domain, widened if data falls outside it.
(double, double) domainFor(MetricDef m, Iterable<double?> values) {
  var lo = m.domainLo, hi = m.domainHi;
  for (final v in values) {
    if (v == null) continue;
    if (v < lo) lo = v.floorToDouble();
    if (v > hi) hi = v.ceilToDouble();
  }
  return (lo, hi);
}

const _tickSteps = {
  BucketUnit.min15: [1, 2, 4, 8, 12, 16, 24, 48],
  BucketUnit.hour: [1, 2, 3, 6, 12, 24, 48],
  BucketUnit.day: [1, 2, 3, 5, 7, 10, 14, 30],
  BucketUnit.month: [1, 2, 3, 6, 12],
};

/// Which bucket indexes get an x-axis label.
List<int> tickIndices(BucketUnit unit, int n, int maxTicks) {
  final steps = _tickSteps[unit]!;
  final need = (n / math.max(1, maxTicks)).ceil();
  final step = steps.firstWhere((s) => s >= need, orElse: () => steps.last);
  return [for (var i = 0; i < n; i += step) i];
}

// ── Formatting (Indonesian, 24 h) ───────────
const _monShort = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
const _monLong = [
  'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni',
  'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember',
];
const _dayShort = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];
const _dayLong = ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'];

String _p2(int n) => n.toString().padLeft(2, '0');

String fmtClock(int t) {
  final d = _dt(t);
  return '${_p2(d.hour)}:${_p2(d.minute)}';
}

String fmtClockSec(int t) {
  final d = _dt(t);
  return '${_p2(d.hour)}:${_p2(d.minute)}:${_p2(d.second)}';
}

String _short(DateTime d) => '${d.day} ${_monShort[d.month - 1]}';
String _long(DateTime d) => '${_dayLong[d.weekday - 1]}, ${d.day} ${_monLong[d.month - 1]} ${d.year}';
String _monthLong(DateTime d) => '${_monLong[d.month - 1]} ${d.year}';
String _dayFull(DateTime d) => '${_dayShort[d.weekday - 1]}, ${d.day} ${_monShort[d.month - 1]} ${d.year}';

String formatDayHeading(int t) => _dayFull(_dt(t));

String formatRangeLabel(Timeframe tf, TimeRange r) {
  final s = _dt(r.start);
  final e = _dt(r.end - 1);
  if (tf == Timeframe.day) return _long(s);
  if (tf == Timeframe.month) return _monthLong(s);
  if (tf == Timeframe.year) return '${s.year}';
  if (startOfDayMs(r.start) == startOfDayMs(r.end - 1)) return _long(s);
  final sameYear = s.year == e.year;
  return '${_short(s)}${sameYear ? '' : ' ${s.year}'} – ${_short(e)} ${e.year}';
}

String formatBucketLabel(BucketUnit u, int t0) {
  final d = _dt(t0);
  switch (u) {
    case BucketUnit.min15:
      return fmtClock(t0);
    case BucketUnit.hour:
      return d.hour == 0 ? _short(d) : fmtClock(t0);
    case BucketUnit.day:
      return _short(d);
    case BucketUnit.month:
      return '${_monShort[d.month - 1]} ${d.year}';
  }
}

String formatBucketRange(BucketUnit u, AggPoint b) {
  switch (u) {
    case BucketUnit.min15:
      return '${fmtClock(b.t0)} – ${fmtClock(b.t1)}';
    case BucketUnit.hour:
      return '${_dayFull(_dt(b.t0))} · ${fmtClock(b.t0)} – ${fmtClock(b.t1)}';
    case BucketUnit.day:
      return _dayFull(_dt(b.t0));
    case BucketUnit.month:
      return _monthLong(_dt(b.t0));
  }
}

String formatDurationMs(int? ms) {
  if (ms == null || ms < 0) return '—';
  final m = (ms / kMin).round();
  if (m < 1) return '< 1 mnt';
  if (m < 60) return '$m mnt';
  return '${m ~/ 60} j ${m % 60} mnt';
}

String formatValue(double? v, [int decimals = 0]) =>
    (v == null || v.isNaN) ? '—' : v.toStringAsFixed(decimals);

String modeLabel(String? mode) {
  final m = (mode ?? '').toLowerCase();
  if (m.contains('sim')) return 'Simulasi';
  if (m.contains('ble') || m.contains('blue')) return 'Bluetooth (BLE)';
  return (mode == null || mode.isEmpty) ? 'Tidak diketahui' : mode;
}

bool isSimMode(String? mode) => (mode ?? '').toLowerCase().contains('sim');

String dayKey(int t) {
  final d = _dt(t);
  return '${d.year}-${d.month}-${d.day}';
}
