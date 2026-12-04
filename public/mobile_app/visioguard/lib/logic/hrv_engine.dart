// HRV pipeline (Tier 3), following handoff_software_v2. The firmware only sends
// RAW IR samples; everything below runs on the phone:
//
//   raw IR window ─▶ IMU / flat-signal gates ─▶ polarity flip (x = −ir)
//   ─▶ Butterworth band-pass 0.7–5 Hz (HP biquad, then LP biquad, causal)
//   ─▶ adaptive-threshold peak detection (k = 0.3, refractory, parabolic interpolation)
//   ─▶ IBI correction (300–2000 ms, ±25 % of the rolling 11-beat median)
//   ─▶ beat-quality gate q = min(validRatio, coverage) ≥ 0.85
//   ─▶ SDNN (all valid IBIs) · RMSSD (adjacent valid IBI pairs only)
//
// Decision (see [evaluateCheck]): median RMSSD / SDNN of the valid check windows
// against the median RMSSD / SDNN of the baseline windows. HR and pNN50 are NOT
// used in the decision (pNN50 is inflated by PPG); pNN50 is still computed
// because the baselines table has a NOT NULL column for it.
//
// Pure Dart (no Flutter), so it can be unit-tested on its own.

import 'dart:math' as math;

import '../core/constants.dart';

class HrvConfig {
  static const contactMinIr = 50000.0; // below this the finger/skin is not on the sensor
  static const minFs = 20.0; // measured sample rate (Hz) below this → window rejected

  // ── quality gates ──
  // IMU gate: scalar jerk = | |a|[n] − |a|[n−1] | in g per sample (NOT the 3-axis norm
  // of the difference: 0.009 was calibrated with the scalar form). At most 5 % of the
  // window's samples may exceed it.
  static const imuJerkMax = 0.009;
  static const imuJerkMaxFrac = 0.05;
  static const imuMinSamples = 20; // fewer accel samples than this → gate not applicable
  // Fallback when the firmware sends pitch only (no accel): head-pitch std in the window.
  static const motionMaxPitchStd = 6.0; // deg
  // Beat quality q = min(validRatio, coverage). The 0.85 has no known empirical basis yet.
  static const minBeatQuality = 0.85;

  // ── pre-process ──
  static const hpCutoffHz = 0.7; // safe for HR ≳ 50 bpm; use 0.5 for lower HR
  static const lpCutoffHz = 5.0;
  static const startupSkipSec = 2.0; // ignore the causal-filter start-up transient

  // ── peak detection ──
  static const peakK = 0.3; // peak must exceed k × (max of the trailing lookback)
  static const peakLookbackSec = 3.0; // trailing (causal) window → also valid for streaming
  static const refractoryMs = 400.0;

  // ── IBI correction ──
  static const ibiMinMs = 300.0, ibiMaxMs = 2000.0;
  static const ibiOutlierFrac = 0.25; // vs. the rolling median
  static const ibiMedianBeats = 11;
  static const minValidIbis = 5; // sanity floor for computing any metric
}

/// Result of analysing one window of raw IR samples.
class HrvWindow {
  final bool valid;
  final String? reason; // why it was rejected
  final double sdnn, rmssd, pnn50, meanHr; // ms, ms, %, bpm
  final int beats, samples; // beats = valid IBIs
  final double fs; // sample rate used (Hz)
  final double quality; // min(validRatio, coverage), 0..1

  const HrvWindow.ok({
    required this.sdnn,
    required this.rmssd,
    required this.pnn50,
    required this.meanHr,
    required this.beats,
    required this.samples,
    required this.fs,
    required this.quality,
  })  : valid = true,
        reason = null;

  const HrvWindow.rejected(this.reason, {this.fs = 0, this.samples = 0, this.quality = 0})
      : valid = false,
        sdnn = 0,
        rmssd = 0,
        pnn50 = 0,
        meanHr = 0,
        beats = 0;
}

// ─── window analysis ────────────────────────────────────────────────────────

/// [ir]: raw IR samples of one window. [fs]: effective sample rate in Hz (measured
/// from the data, not assumed to be exactly 100). [jerkBadFrac]: fraction of the
/// window's IMU samples whose scalar jerk exceeded [HrvConfig.imuJerkMax]
/// (null = no accel data). [pitchStd]: head-pitch std, used only if there is no accel.
HrvWindow analyzeHrvWindow(
  List<double> ir, {
  required double fs,
  double? pitchStd,
  double? jerkBadFrac,
}) {
  final n = ir.length;
  if (fs < HrvConfig.minFs) {
    return HrvWindow.rejected('Laju sampel terlalu rendah (${fs.toStringAsFixed(0)} Hz)', fs: fs, samples: n);
  }
  if (n < fs * 10) return HrvWindow.rejected('Data terlalu sedikit', fs: fs, samples: n);

  // IMU gate
  if (jerkBadFrac != null) {
    if (jerkBadFrac > HrvConfig.imuJerkMaxFrac) {
      return HrvWindow.rejected('Terdeteksi getaran — jaga kacamata dan meja tetap diam', fs: fs, samples: n);
    }
  } else if (pitchStd != null && pitchStd > HrvConfig.motionMaxPitchStd) {
    return HrvWindow.rejected('Gerakan terdeteksi — tetap diam', fs: fs, samples: n);
  }

  // flat signal → no contact / no pulse
  var mean = 0.0;
  for (final v in ir) {
    mean += v;
  }
  mean /= n;
  var m2 = 0.0;
  for (final v in ir) {
    final d = v - mean;
    m2 += d * d;
  }
  if (math.sqrt(m2 / n) < 1) return HrvWindow.rejected('Sinyal datar — periksa kontak sensor', fs: fs, samples: n);

  // polarity flip (raw reflective PPG dips at systole) + band-pass.
  // The constant mean is removed first only to keep the filter start-up small.
  final x = [for (final v in ir) -(v - mean)];
  final sig = _bandpass(x, fs);

  final peaks = _detectPeaks(sig, fs);
  if (peaks.length < 4) {
    return HrvWindow.rejected('Denyut terdeteksi terlalu sedikit (${peaks.length})', fs: fs, samples: n);
  }

  // inter-beat intervals (ms) from the (parabolic-interpolated) peak times
  final ibi = <double>[for (var i = 1; i < peaks.length; i++) peaks[i] - peaks[i - 1]];
  final valid = _validIbis(ibi);
  final m = ibi.length;

  var validCount = 0;
  var validSum = 0.0;
  for (var k = 0; k < m; k++) {
    if (valid[k]) {
      validCount++;
      validSum += ibi[k];
    }
  }

  // beat quality: q = min(validRatio, coverage)
  final validRatio = validCount / m;
  final span = peaks.last - peaks.first; // time from the first to the last detected beat
  final coverage = span > 0 ? (validSum / span).clamp(0.0, 1.0).toDouble() : 0.0;
  final q = math.min(validRatio, coverage);
  if (q < HrvConfig.minBeatQuality) {
    return HrvWindow.rejected(
      'Sinyal kurang stabil (kualitas ${(q * 100).round()} % < ${(HrvConfig.minBeatQuality * 100).round()} %)',
      fs: fs, samples: n, quality: q,
    );
  }
  if (validCount < HrvConfig.minValidIbis) {
    return HrvWindow.rejected('Denyut valid terlalu sedikit ($validCount)', fs: fs, samples: n, quality: q);
  }

  final r = _hrvMetrics(ibi, valid);
  if (r == null) return HrvWindow.rejected('Denyut valid tidak berurutan', fs: fs, samples: n, quality: q);
  return HrvWindow.ok(
    sdnn: r.sdnn, rmssd: r.rmssd, pnn50: r.pnn50, meanHr: r.meanHr,
    beats: validCount, samples: n, fs: fs, quality: q,
  );
}

/// Valid flag per IBI: inside 300–2000 ms AND within ±25 % of the rolling median
/// of 11 beats (centred, clipped at the window edges; the median uses in-range IBIs only).
List<bool> _validIbis(List<double> ibi) {
  final m = ibi.length;
  final inRange = [for (final x in ibi) x >= HrvConfig.ibiMinMs && x <= HrvConfig.ibiMaxMs];
  const half = HrvConfig.ibiMedianBeats ~/ 2;
  final out = List<bool>.filled(m, false);
  for (var k = 0; k < m; k++) {
    if (!inRange[k]) continue;
    final nb = <double>[];
    for (var j = math.max(0, k - half); j <= math.min(m - 1, k + half); j++) {
      if (inRange[j]) nb.add(ibi[j]);
    }
    final med = _median(nb);
    out[k] = (ibi[k] - med).abs() <= HrvConfig.ibiOutlierFrac * med;
  }
  return out;
}

/// SDNN over all valid IBIs; RMSSD / pNN50 only over pairs of ADJACENT valid IBIs
/// (an IBI dropped in between breaks the pair instead of bridging the gap).
({double sdnn, double rmssd, double pnn50, double meanHr})? _hrvMetrics(List<double> ibi, List<bool> valid) {
  final v = <double>[for (var k = 0; k < ibi.length; k++) if (valid[k]) ibi[k]];
  final meanIbi = v.reduce((a, b) => a + b) / v.length;
  var ss = 0.0;
  for (final x in v) {
    ss += (x - meanIbi) * (x - meanIbi);
  }
  final sdnn = math.sqrt(ss / v.length);

  var sq = 0.0, pairs = 0, nn50 = 0;
  for (var k = 0; k < ibi.length - 1; k++) {
    if (!valid[k] || !valid[k + 1]) continue;
    final d = (ibi[k + 1] - ibi[k]).abs();
    sq += d * d;
    pairs++;
    if (d > 50) nn50++;
  }
  if (pairs < 3) return null;
  return (sdnn: sdnn, rmssd: math.sqrt(sq / pairs), pnn50: nn50 / pairs * 100, meanHr: 60000 / meanIbi);
}

/// Peak times in ms (from the window start). Local maxima above k × the maximum of
/// the trailing [HrvConfig.peakLookbackSec] (causal → same code works for streaming),
/// refractory period (the higher of two close peaks wins), parabolic refinement.
List<double> _detectPeaks(List<double> sig, double fs) {
  final n = sig.length;
  final start = math.max(1, (HrvConfig.startupSkipSec * fs).round());
  final look = math.max(2, (HrvConfig.peakLookbackSec * fs).round());

  // trailing max via a monotonic deque, starting after the start-up transient
  final trail = List<double>.filled(n, 0);
  final dq = <int>[];
  var head = 0;
  for (var i = start - 1; i < n; i++) {
    while (dq.length > head && sig[dq.last] <= sig[i]) {
      dq.removeLast();
    }
    dq.add(i);
    while (dq[head] <= i - look) {
      head++;
    }
    trail[i] = sig[dq[head]];
  }

  final idx = <int>[];
  for (var i = start; i < n - 1; i++) {
    if (sig[i] > sig[i - 1] && sig[i] >= sig[i + 1] && sig[i] > 0 && sig[i] >= HrvConfig.peakK * trail[i]) {
      if (idx.isNotEmpty && (i - idx.last) * 1000 / fs < HrvConfig.refractoryMs) {
        if (sig[i] > sig[idx.last]) idx[idx.length - 1] = i;
      } else {
        idx.add(i);
      }
    }
  }

  return [
    for (final i in idx)
      () {
        final y0 = sig[i - 1], y1 = sig[i], y2 = sig[i + 1];
        final den = y0 - 2 * y1 + y2;
        final off = den == 0 ? 0.0 : (0.5 * (y0 - y2) / den).clamp(-0.5, 0.5).toDouble();
        return (i + off) * 1000 / fs;
      }(),
  ];
}

// ─── band-pass: 2nd-order Butterworth HP, then 2nd-order Butterworth LP (causal) ───

typedef _Bq = ({double b0, double b1, double b2, double a1, double a2});

_Bq _butter2(double fc, double fs, {required bool highPass}) {
  final k = math.tan(math.pi * fc / fs);
  const q = 0.7071067811865476; // 1/√2
  final norm = 1 / (1 + k / q + k * k);
  final a1 = 2 * (k * k - 1) * norm;
  final a2 = (1 - k / q + k * k) * norm;
  if (highPass) {
    return (b0: norm, b1: -2 * norm, b2: norm, a1: a1, a2: a2);
  }
  final b0 = k * k * norm;
  return (b0: b0, b1: 2 * b0, b2: b0, a1: a1, a2: a2);
}

List<double> _biquad(List<double> x, _Bq c) {
  final y = List<double>.filled(x.length, 0);
  var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0;
  for (var i = 0; i < x.length; i++) {
    final v = c.b0 * x[i] + c.b1 * x1 + c.b2 * x2 - c.a1 * y1 - c.a2 * y2;
    x2 = x1;
    x1 = x[i];
    y2 = y1;
    y1 = v;
    y[i] = v;
  }
  return y;
}

List<double> _bandpass(List<double> x, double fs) {
  final hp = _biquad(x, _butter2(HrvConfig.hpCutoffHz, fs, highPass: true));
  return _biquad(hp, _butter2(HrvConfig.lpCutoffHz, fs, highPass: false));
}

double _median(List<double> v) {
  final s = [...v]..sort();
  final n = s.length;
  return n.isOdd ? s[n ~/ 2] : (s[n ~/ 2 - 1] + s[n ~/ 2]) / 2;
}

// ─── baseline & decision ────────────────────────────────────────────────────

class HrvBaseline {
  final double sdnn, rmssd, pnn50, meanHr;
  final int windows; // valid windows the medians were taken from
  const HrvBaseline({
    required this.sdnn,
    required this.rmssd,
    required this.pnn50,
    required this.meanHr,
    required this.windows,
  });

  /// MEDIAN of each indicator over the valid windows (RMSSD and SDNN separately).
  factory HrvBaseline.fromWindows(List<HrvWindow> w) {
    double med(double Function(HrvWindow) f) => _median(w.map(f).toList());
    return HrvBaseline(
      sdnn: med((x) => x.sdnn),
      rmssd: med((x) => x.rmssd),
      pnn50: med((x) => x.pnn50),
      meanHr: med((x) => x.meanHr),
      windows: w.length,
    );
  }
}

class IndicatorDelta {
  final double base, now, pct; // pct = (now - base) / base * 100
  final bool dropped;
  const IndicatorDelta(this.base, this.now, this.pct, this.dropped);
}

IndicatorDelta? _delta(double base, double now, bool Function(double pct) isDrop) {
  if (base < 1e-6) return null; // cannot compute a % change
  final pct = (now - base) / base * 100;
  return IndicatorDelta(base, now, pct, isDrop(pct));
}

/// stable  : no RMSSD drop beyond the threshold
/// mild    : RMSSD dropped ≥ [fatigueDropRmssd] but SDNN did not   → softer message
/// lowered : RMSSD dropped ≥ [fatigueDropRmssd] AND SDNN dropped    → "consider a break"
enum HrvStatus { stable, mild, lowered }

class FatigueResult {
  final HrvStatus status;
  final IndicatorDelta rmssd, sdnn; // median of the valid check windows vs. the baseline median
  final int validWindows, totalWindows; // "2 of 3 valid"
  final double meanHr; // median HR of the valid windows (informational)
  final HrvBaseline baseline;
  final DateTime at;
  const FatigueResult({
    required this.status,
    required this.rmssd,
    required this.sdnn,
    required this.validWindows,
    required this.totalWindows,
    required this.meanHr,
    required this.baseline,
    required this.at,
  });

  /// "HRV lowered vs. baseline" (both indicators). Kept under the old name for
  /// the session summary / history.
  bool get fatigued => status == HrvStatus.lowered;
}

/// Null when the check is not valid: fewer than [checkMinValid] valid windows
/// (nothing is decided from rejected data) or a baseline that cannot be compared.
FatigueResult? evaluateCheck(HrvBaseline b, List<HrvWindow> windows) {
  final ok = [for (final w in windows) if (w.valid) w];
  if (ok.length < checkMinValid) return null;

  final rm = _median([for (final w in ok) w.rmssd]);
  final sd = _median([for (final w in ok) w.sdnn]);
  final dr = _delta(b.rmssd, rm, (p) => p <= -fatigueDropRmssd * 100);
  final ds = _delta(b.sdnn, sd, (p) => p < 0);
  if (dr == null || ds == null) return null;

  final status = !dr.dropped ? HrvStatus.stable : (ds.dropped ? HrvStatus.lowered : HrvStatus.mild);
  return FatigueResult(
    status: status,
    rmssd: dr,
    sdnn: ds,
    validWindows: ok.length,
    totalWindows: windows.length,
    meanHr: _median([for (final w in ok) w.meanHr]),
    baseline: b,
    at: DateTime.now(),
  );
}
