// 3D head for the calibration card: the real GLB model shown in a WebView
// (Google <model-viewer>, bundled offline in assets/head/) and rotated by the
// IMU, same mapping as the desktop ImuVisualizer.
//
// Until the model has loaded — or if it can't (head.glb missing, WebView
// error) — the old CustomPainter head is shown instead, so the card is never
// empty. Same constructor as before, so CalibrationCard needs no change.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/asset_server.dart';
import '../../core/theme.dart';

// Desktop mapping: SENSITIVITY = 0.02 rad per degree of IMU angle, yaw ×5.
// Tune these two numbers if the head moves too much / too little.
const _gain = 0.02 * 180 / math.pi; // ≈ 1.146 output° per IMU°
const _yawGain = _gain * 5;

class HeadView extends StatefulWidget {
  final double roll, pitch, yaw; // degrees, relative to calibration
  const HeadView({super.key, required this.roll, required this.pitch, required this.yaw});

  @override
  State<HeadView> createState() => _HeadViewState();
}

class _HeadViewState extends State<HeadView> {
  WebViewController? _web;
  bool _loaded = false; // model-viewer reported 'load'
  bool _failed = false; // server/WebView/model error → keep the placeholder

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    try {
      final port = await LocalAssetServer.instance.start();
      final c = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(const Color(0xFFF0F0F0))
        ..addJavaScriptChannel('VG', onMessageReceived: (m) {
          if (!mounted) return;
          if (m.message == 'loaded') {
            setState(() => _loaded = true);
            _push();
          } else if (m.message == 'error') {
            setState(() => _failed = true);
          }
        })
        ..loadRequest(Uri.parse('http://127.0.0.1:$port/index.html'));
      if (!mounted) return;
      setState(() => _web = c);
    } catch (e) {
      debugPrint('HeadView: could not start 3D viewer: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void didUpdateWidget(HeadView old) {
    super.didUpdateWidget(old);
    if (_loaded) _push();
  }

  /// Sends the pose to the page. Signs/axes match the desktop:
  ///   rotation.z = -roll, rotation.x = +pitch, rotation.y = -yaw.
  void _push() {
    final r = (-widget.roll * _gain).toStringAsFixed(2);
    final p = (widget.pitch * _gain).toStringAsFixed(2);
    final y = (-widget.yaw * _yawGain).toStringAsFixed(2);
    _web?.runJavaScript('window.vgSetHead && vgSetHead($r, $p, $y)');
  }

  @override
  Widget build(BuildContext context) {
    final web = _web;
    return Stack(fit: StackFit.expand, children: [
      // IgnorePointer: touches scroll the page instead of being eaten by the WebView
      if (web != null && !_failed) IgnorePointer(child: WebViewWidget(controller: web)),
      if (!_loaded) _PlaceholderHead(roll: widget.roll, pitch: widget.pitch, yaw: widget.yaw),
    ]);
  }
}

// ─────────────────────────────────────────────
// Fallback: simple glasses-wearing head drawn with a CustomPainter and rotated
// with a perspective Matrix4 (the previous implementation).
// ─────────────────────────────────────────────

double _rad(double deg) => deg.clamp(-60.0, 60.0).toDouble() * math.pi / 180;

class _PlaceholderHead extends StatelessWidget {
  final double roll, pitch, yaw;
  const _PlaceholderHead({required this.roll, required this.pitch, required this.yaw});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFFF0F0F0),
      child: Center(
        child: _Smooth(
          value: roll,
          builder: (r) => _Smooth(
            value: pitch,
            builder: (p) => _Smooth(
              value: yaw,
              builder: (y) => Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, 0.0015)
                  ..rotateX(_rad(p))
                  ..rotateY(_rad(-y))
                  ..rotateZ(_rad(-r)),
                child: const CustomPaint(size: Size(150, 190), painter: _HeadPainter()),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Eases towards new values so 15 Hz updates look fluid.
class _Smooth extends StatelessWidget {
  final double value;
  final Widget Function(double) builder;
  const _Smooth({required this.value, required this.builder});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(end: value),
        duration: const Duration(milliseconds: 120),
        builder: (_, v, __) => builder(v),
      );
}

class _HeadPainter extends CustomPainter {
  const _HeadPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final fill = Paint()..color = const Color(0xFFE3ECFA);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = Vg.tabActive;

    // head
    final head = Rect.fromLTWH(w * 0.12, h * 0.04, w * 0.76, h * 0.88);
    canvas.drawOval(head, fill);
    canvas.drawOval(head, line..strokeWidth = 2.5);

    // glasses
    final lens = Paint()..style = PaintingStyle.stroke..strokeWidth = 4..color = Vg.slate500;
    final l = RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.2, h * 0.34, w * 0.26, h * 0.15), const Radius.circular(10));
    final r = RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.54, h * 0.34, w * 0.26, h * 0.15), const Radius.circular(10));
    canvas.drawRRect(l, lens);
    canvas.drawRRect(r, lens);
    canvas.drawLine(Offset(w * 0.46, h * 0.40), Offset(w * 0.54, h * 0.40), lens);

    // nose + mouth (so pitch/yaw are readable)
    final f = Paint()..style = PaintingStyle.stroke..strokeWidth = 2.5..strokeCap = StrokeCap.round..color = Vg.slate400;
    canvas.drawLine(Offset(w * 0.5, h * 0.48), Offset(w * 0.5, h * 0.60), f);
    canvas.drawArc(Rect.fromLTWH(w * 0.38, h * 0.64, w * 0.24, h * 0.12), 0.2, math.pi - 0.4, false, f);
  }

  @override
  bool shouldRepaint(_HeadPainter old) => false;
}
