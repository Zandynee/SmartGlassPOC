// Line chart for Data Riwayat (CustomPainter port of the web SVG chart).
//  • x-axis: time buckets (15 min / hour / day / month)
//  • y-axis follows the FIRST active metric; other metrics use their own scale
//  • threshold zones of the first metric drawn behind the lines
//  • touch / drag: guide line + tooltip with every active metric's real value

import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../logic/history_utils.dart';

const double _padL = 44, _padR = 12, _padT = 24, _padB = 30;

class HistoryChart extends StatefulWidget {
  final List<AggPoint> points;
  final BucketUnit unit;
  final List<MetricDef> metrics; // >= 1
  final bool loading;
  final double height;
  const HistoryChart({
    super.key,
    required this.points,
    required this.unit,
    required this.metrics,
    this.loading = false,
    this.height = 280,
  });

  @override
  State<HistoryChart> createState() => _HistoryChartState();
}

class _HistoryChartState extends State<HistoryChart> {
  int? _hover;

  @override
  Widget build(BuildContext context) {
    final metrics = widget.metrics;
    final points = widget.points;
    final primary = metrics.first;
    final n = points.length;

    final domains = <String, (double, double)>{
      for (final m in metrics) m.id: domainFor(m, points.map((p) => p.values[m.id])),
    };
    final hasData = points.any((p) => metrics.any((m) => p.values[m.id] != null));
    final hover = (_hover != null && _hover! < n) ? _hover : null;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      // ── legend ──
      Wrap(spacing: 14, runSpacing: 4, children: [
        for (var i = 0; i < metrics.length; i++)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 18, height: 3,
              decoration: BoxDecoration(color: metrics[i].color, borderRadius: BorderRadius.circular(2)),
            ),
            const SizedBox(width: 6),
            Text(
              '${metrics[i].label} (${metrics[i].unit}'
              '${i > 0 ? ', skala ${domains[metrics[i].id]!.$1.round()}–${domains[metrics[i].id]!.$2.round()}' : ''})',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ]),
      ]),
      const SizedBox(height: 6),
      Wrap(spacing: 12, runSpacing: 4, children: [
        for (final z in primary.zones)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 12, height: 12,
              decoration: BoxDecoration(
                color: z.color.withAlpha(46),
                border: Border.all(color: z.color.withAlpha(136)),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(width: 5),
            Text(z.label, style: const TextStyle(fontSize: 11, color: Vg.slate500)),
          ]),
      ]),
      const SizedBox(height: 10),

      // ── plot ──
      SizedBox(
        height: widget.height,
        child: LayoutBuilder(builder: (context, c) {
          final w = c.maxWidth, h = c.maxHeight;
          final innerW = math.max(0.0, w - _padL - _padR);
          final bandW = n > 0 ? innerW / n : innerW;
          double xOf(int i) => _padL + (i + 0.5) * bandW;

          void setHover(double dx) {
            if (n == 0 || bandW <= 0) return;
            final i = ((dx - _padL) / bandW).floor().clamp(0, n - 1).toInt();
            setState(() => _hover = i);
          }

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => setHover(d.localPosition.dx),
            onHorizontalDragStart: (d) => setHover(d.localPosition.dx),
            onHorizontalDragUpdate: (d) => setHover(d.localPosition.dx),
            child: Stack(children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _ChartPainter(
                    points: points,
                    unit: widget.unit,
                    metrics: metrics,
                    domains: domains,
                    hover: hover,
                  ),
                ),
              ),
              if (hover != null)
                Positioned(
                  top: _padT + 6,
                  left: xOf(hover) > w * 0.6 ? null : xOf(hover) + 10,
                  right: xOf(hover) > w * 0.6 ? (w - xOf(hover)) + 10 : null,
                  child: IgnorePointer(
                    child: _Tooltip(unit: widget.unit, point: points[hover], metrics: metrics),
                  ),
                ),
              if (!hasData)
                Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                    decoration: BoxDecoration(
                      color: Colors.white.withAlpha(230),
                      border: Border.all(color: Vg.border),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(widget.loading ? 'Memuat data…' : 'Belum ada data pada rentang ini',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                      if (!widget.loading)
                        const Padding(
                          padding: EdgeInsets.only(top: 2),
                          child: Text('Rekam sesi dari Beranda, atau ganti periode.',
                              style: TextStyle(fontSize: 11, color: Vg.slate500)),
                        ),
                    ]),
                  ),
                ),
            ]),
          );
        }),
      ),
      if (metrics.length > 1)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            'Sumbu Y mengikuti ${primary.label}. Metrik lain memakai skalanya sendiri (lihat legenda); '
            'sentuh grafik untuk membaca nilai sebenarnya.',
            style: const TextStyle(fontSize: 11, color: Vg.slate500),
          ),
        ),
    ]);
  }
}

class _Tooltip extends StatelessWidget {
  final BucketUnit unit;
  final AggPoint point;
  final List<MetricDef> metrics;
  const _Tooltip({required this.unit, required this.point, required this.metrics});

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minWidth: 150, maxWidth: 220),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFF0F172A),
          borderRadius: BorderRadius.circular(12),
          boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 10)],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(formatBucketRange(unit, point),
              style: const TextStyle(color: Color(0xFFE2E8F0), fontSize: 11, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          for (final m in metrics)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(width: 8, height: 8, decoration: BoxDecoration(color: m.color, shape: BoxShape.circle)),
                  const SizedBox(width: 6),
                  Text(m.label, style: const TextStyle(color: Colors.white, fontSize: 11)),
                ]),
                const SizedBox(width: 10),
                Text(
                  point.values[m.id] == null
                      ? '—'
                      : '${formatValue(point.values[m.id], m.decimals)} ${m.unit}',
                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
                ),
              ]),
            ),
        ]),
      );
}

class _ChartPainter extends CustomPainter {
  final List<AggPoint> points;
  final BucketUnit unit;
  final List<MetricDef> metrics;
  final Map<String, (double, double)> domains;
  final int? hover;

  _ChartPainter({
    required this.points,
    required this.unit,
    required this.metrics,
    required this.domains,
    required this.hover,
  });

  void _text(Canvas c, String s, Offset o,
      {double size = 11, Color color = Vg.slate500, bool bold = false, String align = 'left', bool vCenter = false}) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(fontSize: size, color: color, fontWeight: bold ? FontWeight.w700 : FontWeight.w400),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final dx = align == 'right' ? o.dx - tp.width : align == 'center' ? o.dx - tp.width / 2 : o.dx;
    final dy = vCenter ? o.dy - tp.height / 2 : o.dy;
    tp.paint(c, Offset(dx, dy));
  }

  void _dashed(Canvas c, Offset a, Offset b, Paint p, {double dash = 5, double gap = 4}) {
    final total = (b - a).distance;
    if (total == 0) return;
    final dir = (b - a) / total;
    var d = 0.0;
    while (d < total) {
      final e = math.min(d + dash, total);
      c.drawLine(a + dir * d, a + dir * e, p);
      d += dash + gap;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final n = points.length;
    final innerW = math.max(0.0, size.width - _padL - _padR);
    final innerH = math.max(0.0, size.height - _padT - _padB);
    final bandW = n > 0 ? innerW / n : innerW;
    final primary = metrics.first;
    final (pd0, pd1) = domains[primary.id]!;

    double xOf(int i) => _padL + (i + 0.5) * bandW;
    double yOf(String id, double v) {
      final (d0, d1) = domains[id]!;
      final span = (d1 - d0) == 0 ? 1.0 : (d1 - d0);
      return _padT + innerH - ((v - d0) / span) * innerH;
    }

    // threshold zones (primary metric)
    for (final z in primary.zones) {
      final lo = math.max(z.from, pd0);
      final hi = math.min(z.to, pd1);
      if (hi <= lo) continue;
      final yTop = yOf(primary.id, hi);
      final yBot = yOf(primary.id, lo);
      canvas.drawRect(Rect.fromLTRB(_padL, yTop, _padL + innerW, yBot), Paint()..color = z.color.withAlpha(33));
      if (z.from > pd0) {
        _dashed(canvas, Offset(_padL, yBot), Offset(_padL + innerW, yBot),
            Paint()..color = z.color.withAlpha(140)..strokeWidth = 1);
      }
    }

    // y grid + labels
    final grid = Paint()..color = const Color(0xB3CBD5E1)..strokeWidth = 1;
    for (final v in niceTicks(pd0, pd1, 5)) {
      final y = yOf(primary.id, v);
      canvas.drawLine(Offset(_padL, y), Offset(_padL + innerW, y), grid);
      _text(canvas, v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1),
          Offset(_padL - 8, y), align: 'right', vCenter: true);
    }
    _text(canvas, primary.unit, Offset(_padL - 8, 2), size: 10, bold: true, align: 'right', color: const Color(0xFF475569));

    // x axis
    final axis = Paint()..color = const Color(0xFF94A3B8)..strokeWidth = 1;
    canvas.drawLine(Offset(_padL, _padT + innerH), Offset(_padL + innerW, _padT + innerH), axis);
    if (n > 0) {
      for (final i in tickIndices(unit, n, math.max(1, innerW ~/ 62))) {
        canvas.drawLine(Offset(xOf(i), _padT + innerH), Offset(xOf(i), _padT + innerH + 4), axis);
        _text(canvas, formatBucketLabel(unit, points[i].t0), Offset(xOf(i), _padT + innerH + 8),
            size: 10, align: 'center');
      }
    }

    // series (first metric drawn last = on top)
    for (final m in metrics.reversed) {
      // consecutive runs of non-null points
      final segs = <List<int>>[];
      var cur = <int>[];
      for (var i = 0; i < n; i++) {
        if (points[i].values[m.id] == null) {
          if (cur.isNotEmpty) segs.add(cur);
          cur = <int>[];
        } else {
          cur.add(i);
        }
      }
      if (cur.isNotEmpty) segs.add(cur);

      final line = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = m.color;

      for (final seg in segs) {
        if (seg.length > 1) {
          final path = Path();
          for (var k = 0; k < seg.length; k++) {
            final x = xOf(seg[k]);
            final y = yOf(m.id, points[seg[k]].values[m.id]!);
            k == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
          }
          canvas.drawPath(path, line);
        }
        // markers on sparse charts / short runs so a 2-point session stays visible
        if (n <= 48 || seg.length <= 4) {
          for (final i in seg) {
            final c = Offset(xOf(i), yOf(m.id, points[i].values[m.id]!));
            final r = seg.length == 1 ? 4.0 : 3.0;
            canvas.drawCircle(c, r + 1.5, Paint()..color = Colors.white);
            canvas.drawCircle(c, r, Paint()..color = m.color);
          }
        }
      }
    }

    // hover guide
    final h = hover;
    if (h != null && h < n) {
      _dashed(canvas, Offset(xOf(h), _padT), Offset(xOf(h), _padT + innerH),
          Paint()..color = const Color(0x590F172A)..strokeWidth = 1, dash: 3, gap: 3);
      for (final m in metrics) {
        final v = points[h].values[m.id];
        if (v == null) continue;
        final c = Offset(xOf(h), yOf(m.id, v));
        canvas.drawCircle(c, 6, Paint()..color = m.color);
        canvas.drawCircle(c, 3, Paint()..color = Colors.white);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ChartPainter old) => true;
}
