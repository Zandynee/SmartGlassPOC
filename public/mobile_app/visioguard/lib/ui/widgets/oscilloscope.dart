// Scrolling PPG waveform on a canvas, styled like a CRT oscilloscope.
// Reads the engine's display buffer on every frame (no widget rebuilds).

import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../../logic/ppg_engine.dart';

class Oscilloscope extends StatefulWidget {
  final PpgEngine engine;
  final bool live;
  const Oscilloscope({super.key, required this.engine, required this.live});

  @override
  State<Oscilloscope> createState() => _OscilloscopeState();
}

class _OscilloscopeState extends State<Oscilloscope> with SingleTickerProviderStateMixin {
  late final AnimationController _ticker =
      AnimationController(vsync: this, duration: const Duration(seconds: 1))..repeat();

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: AspectRatio(
          aspectRatio: 3,
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _ScopePainter(widget.engine, widget.live, _ticker),
              size: Size.infinite,
            ),
          ),
        ),
      );
}

class _ScopePainter extends CustomPainter {
  final PpgEngine engine;
  final bool live;
  _ScopePainter(this.engine, this.live, Listenable repaint) : super(repaint: repaint);

  static const _green = Color(0xFF00FF55);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF020D02));

    final grid = Paint()..strokeWidth = 1..color = const Color(0x1700FF50);
    for (var c = 1; c < 12; c++) {
      canvas.drawLine(Offset(c / 12 * w, 0), Offset(c / 12 * w, h), grid);
    }
    for (var r = 1; r < 6; r++) {
      canvas.drawLine(Offset(0, r / 6 * h), Offset(w, r / 6 * h), grid);
    }

    final snap = live ? engine.displaySnapshot() : null;
    if (snap == null || snap.length < 2) {
      canvas.drawLine(
        Offset(0, h * 0.82), Offset(w, h * 0.82),
        Paint()..strokeWidth = 2..color = const Color(0x4700FF50),
      );
      return;
    }

    final tStart = DateTime.now().millisecondsSinceEpoch - PpgEngine.displayWindowMs;
    double toX(int t) => (t - tStart) / PpgEngine.displayWindowMs * w;
    double toY(double v) => h * 0.88 - v * h * 0.78;

    final path = Path()..moveTo(toX(snap.first.t), toY(snap.first.vNorm));
    for (final p in snap.skip(1)) {
      path.lineTo(toX(p.t), toY(p.vNorm));
    }

    // glow
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7
        ..color = const Color(0x3800FF55)
        ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 6),
    );
    // trace
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeJoin = StrokeJoin.round
        ..color = _green,
    );
    // head dot
    final last = snap.last;
    final dx = toX(last.t);
    if (dx >= 0 && dx <= w) {
      canvas.drawCircle(Offset(dx, toY(last.vNorm)), 4.5, Paint()..color = _green);
    }
  }

  @override
  bool shouldRepaint(_ScopePainter old) => old.live != live;
}
