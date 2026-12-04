// PPG logic (ppgService.js) as an instance instead of module globals:
// HR ring buffer + zero-crossing BPM, scrolling display buffer for the
// oscilloscope, fatigue index, simulation and the BLE parser.

import 'dart:convert';
import 'dart:math' as math;
import '../data/models.dart';

class PpgPoint {
  final int t; // ms since epoch
  final double vNorm; // 0..1
  const PpgPoint(this.t, this.vNorm);
}

class PpgEngine {
  static const bufferSize = 30; // ~3 s @ 100 ms
  static const contactMin = 50000;
  static const fatigueHrThreshold = 90;
  static const displayWindowMs = 8000;

  final _ir = List<double>.filled(bufferSize, 0);
  final _ts = List<int>.filled(bufferSize, 0);
  int _head = 0;
  int _count = 0;

  final _display = <({int t, double v})>[];
  double _simPhase = 0;

  // ── display buffer ──
  void pushIrToDisplay(double v) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final cutoff = now - displayWindowMs;
    var trim = 0;
    while (trim < _display.length && _display[trim].t < cutoff) {
      trim++;
    }
    if (trim > 0) _display.removeRange(0, trim);
    _display.add((t: now, v: v));
  }

  /// Normalized snapshot for the oscilloscope, or null when there is no AC signal.
  List<PpgPoint>? displaySnapshot() {
    if (_display.length < 2) return null;
    var mn = double.infinity, mx = -double.infinity;
    for (final s in _display) {
      if (s.v < mn) mn = s.v;
      if (s.v > mx) mx = s.v;
    }
    final range = mx - mn;
    if (range < 500) return null; // flat noise
    return [for (final s in _display) PpgPoint(s.t, (s.v - mn) / range)];
  }

  void reset() {
    _ir.fillRange(0, bufferSize, 0);
    _ts.fillRange(0, bufferSize, 0);
    _head = 0;
    _count = 0;
    _display.clear();
    _simPhase = 0;
  }

  // ── HR ──
  void _pushIr(double v) {
    final idx = _head % bufferSize;
    _ir[idx] = v;
    _ts[idx] = DateTime.now().millisecondsSinceEpoch;
    _head = (_head + 1) % bufferSize;
    if (_count < bufferSize) _count++;
  }

  double? _calcHr() {
    if (_count < 5) return null;
    final n = math.min(_count, bufferSize);
    final startIdx = _count < bufferSize ? 0 : _head;
    final samples = <double>[];
    final times = <int>[];
    for (var i = 0; i < n; i++) {
      final idx = (startIdx + i) % bufferSize;
      samples.add(_ir[idx]);
      times.add(_ts[idx]);
    }
    if (times[0] == 0) return null;

    final mean = samples.reduce((a, b) => a + b) / samples.length;
    final cross = <double>[];
    var wasBelow = samples[0] < mean;
    for (var i = 1; i < samples.length; i++) {
      final isBelow = samples[i] < mean;
      if (wasBelow && !isBelow) {
        final frac = (mean - samples[i - 1]) / (samples[i] - samples[i - 1]);
        cross.add(times[i - 1] + frac * (times[i] - times[i - 1]));
      }
      wasBelow = isBelow;
    }
    if (cross.length < 2) return null;

    var total = 0.0;
    for (var i = 1; i < cross.length; i++) {
      total += cross[i] - cross[i - 1];
    }
    final bpm = 60000 / (total / (cross.length - 1));
    return (bpm < 40 || bpm > 200) ? null : bpm;
  }

  double _fatigueIndex(double bpm) {
    if (bpm <= fatigueHrThreshold) {
      final ratio = math.max(0, (bpm - 40) / (fatigueHrThreshold - 40));
      return (ratio * 30).roundToDouble();
    }
    final ratio = math.min(1, (bpm - fatigueHrThreshold) / (200 - fatigueHrThreshold));
    return (30 + ratio * 70).roundToDouble();
  }

  // ── BLE parser: {"ir":X,"red":X,"contact_status":"CONTACT"} ──
  Ppg? parseBle(String raw) {
    try {
      final d = jsonDecode(raw) as Map<String, dynamic>;
      if (d['ir'] == null) return null;
      final ir = (d['ir'] as num).toDouble();
      final red = ((d['red'] ?? 0) as num).toDouble();
      final contact = (d['contact_status'] as String?) ?? 'UNKNOWN';

      if (contact == 'NO_CONTACT' || ir < contactMin) {
        reset();
        return Ppg(
          hrBpm: 0, fatigueIndex: 0, fatigueStatus: 'NO_CONTACT',
          irRaw: ir.round(), redRaw: red.round(), hrDetectable: false,
        );
      }

      _pushIr(ir);
      pushIrToDisplay(ir);

      final bpm = _calcHr();
      if (bpm == null) {
        return Ppg(
          hrBpm: 0, fatigueIndex: 0, fatigueStatus: 'UNKNOWN',
          irRaw: ir.round(), redRaw: red.round(), hrDetectable: false,
        );
      }
      final fi = _fatigueIndex(bpm);
      return Ppg(
        hrBpm: bpm,
        fatigueIndex: fi,
        fatigueStatus: fi > 75 ? 'FATIGUED' : 'FRESH',
        irRaw: ir.round(),
        redRaw: red.round(),
        hrDetectable: true,
      );
    } catch (_) {
      return null;
    }
  }

  /// Feed a whole BLE batch (≈10 samples @100 Hz) to the oscilloscope.
  /// Samples get their own timestamps, 10 ms apart, ending at [nowMs].
  void pushBatch(List<double> ir, String contact, int nowMs) {
    if (ir.isEmpty) return;
    if (contact == 'NO_CONTACT' || ir.last < contactMin) {
      _display.clear();
      return;
    }
    for (var i = 0; i < ir.length; i++) {
      _display.add((t: nowMs - (ir.length - 1 - i) * 10, v: ir[i]));
    }
    final cutoff = nowMs - displayWindowMs;
    _display.removeWhere((s) => s.t < cutoff);
  }

  // ── simulation ──
  static double _shape(double phase) {
    final sys = math.exp(-math.pow((phase - 0.20) * 11.0, 2));
    final dic = 0.38 * math.exp(-math.pow((phase - 0.46) * 16.0, 2));
    return math.max(0.0, sys + dic);
  }

  /// Advance 20 ms and push a synthetic IR sample (oscilloscope feed).
  void pushSimulatedIrSample(double bpm) {
    final period = 60 / math.max(40, bpm);
    _simPhase = (_simPhase + 0.02 / period) % 1;
    pushIrToDisplay((80000 + 18000 * _shape(_simPhase)).roundToDouble());
  }

  final _rnd = math.Random();

  /// State tick every 100 ms.
  Ppg nextSimulated(Ppg prev) {
    final hr = ((prev.hrBpm == 0 ? 75.0 : prev.hrBpm) + (_rnd.nextDouble() - 0.5) * 4)
        .clamp(60.0, 100.0)
        .toDouble();
    final fi = ((prev.fatigueIndex == 0 ? 30.0 : prev.fatigueIndex) +
            (_rnd.nextDouble() - 0.5) * 6)
        .clamp(0.0, 100.0)
        .toDouble();
    final shape = _shape(_simPhase);
    return Ppg(
      hrBpm: hr,
      fatigueIndex: fi,
      fatigueStatus: fi > 75 ? 'FATIGUED' : 'FRESH',
      irRaw: (80000 + 18000 * shape).round(),
      redRaw: (62000 + 14000 * shape).round(),
      hrDetectable: true,
    );
  }
}
