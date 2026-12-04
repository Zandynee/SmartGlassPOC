// Tier-3 application flow, driven by the firmware state (stateChar):
//
//   BASELINE_CREATION ─(app saves baseline, writes 1)─▶ WORK_MODE
//   WORK_MODE ─(Timer_D > threshold, user says yes, writes 2)─▶ CHECK_MODE
//   CHECK_MODE ─(3 windows measured, user continues, writes 1)─▶ WORK_MODE
//
// HRV protocol (handoff_software_v2):
//   baseline : 6 windows × 60 s, no overlap; accepted if ≥ 5 pass the quality gates
//              (median RMSSD / SDNN of the valid ones). Otherwise it is rejected and restarted.
//   check    : 3 windows × 60 s; valid if ≥ 2 pass. Decision = median RMSSD / SDNN vs. baseline.
//   IMU stays active during every window (motion / vibration gate).
//
// This class holds no BLE and no UI: it consumes samples + state changes and
// produces a [FlowSnapshot] and [FlowEvent]s. The controller does the I/O.

import 'dart:math' as math;

import '../ble/glasses_link.dart';
import '../core/constants.dart';
import '../data/models.dart';
import 'calibration.dart';
import 'hrv_engine.dart';

enum BaselineStep { choose, ppg, posture, saving, done }
enum CheckPhase { idle, measuring, done, failed }
enum FlowEventType { baselineReady, promptCheck, checkDone }

class FlowEvent {
  final FlowEventType type;
  final UserBaseline? baseline;
  final FatigueResult? result;
  const FlowEvent(this.type, {this.baseline, this.result});
}

class FlowSnapshot {
  final GlassesState glasses;

  // BASELINE_CREATION
  final BaselineStep bStep;
  final bool wantPpg, wantImu; // which baseline parts this run records
  final int bWindowsValid; // windows that passed the quality gates
  final int bWindowsDone; // windows finished so far (valid or rejected)
  final double winProgress; // 0..1 of the current HRV window
  final bool contact; // finger on sensor
  final double fs; // effective PPG sample rate of the last window (Hz)
  final int ppgPackets, ppgLost; // PPG packets received / lost in this state
  final String? note; // last rejection reason / hint
  final bool postureCapturing;
  final double postureProgress; // 0..1
  final double? livePitch;
  final bool savedBaselineAvailable;

  // WORK_MODE
  final int workSeconds; // Timer_D
  final bool promptCheck;

  // CHECK_MODE
  final CheckPhase checkPhase;
  final double checkProgress; // 0..1
  final int checkWindowsDone; // windows finished so far (valid or rejected)
  final int checkWindowsValid;
  final FatigueResult? checkResult;
  final String? checkFailReason;
  final double liveBpm; // mean HR of the last valid window (0 = none)

  // history of this session
  final FatigueResult? lastFatigue;
  final List<FatigueResult> checks;

  const FlowSnapshot({
    required this.glasses,
    required this.bStep,
    required this.wantPpg,
    required this.wantImu,
    required this.bWindowsValid,
    required this.bWindowsDone,
    required this.winProgress,
    required this.contact,
    required this.fs,
    required this.ppgPackets,
    required this.ppgLost,
    required this.note,
    required this.postureCapturing,
    required this.postureProgress,
    required this.livePitch,
    required this.savedBaselineAvailable,
    required this.workSeconds,
    required this.promptCheck,
    required this.checkPhase,
    required this.checkProgress,
    required this.checkWindowsDone,
    required this.checkWindowsValid,
    required this.checkResult,
    required this.checkFailReason,
    required this.liveBpm,
    required this.lastFatigue,
    required this.checks,
  });

  static const initial = FlowSnapshot(
    glasses: GlassesState.unknown, bStep: BaselineStep.choose, wantPpg: true, wantImu: true, bWindowsValid: 0, bWindowsDone: 0, winProgress: 0,
    contact: false, fs: 0, ppgPackets: 0, ppgLost: 0, note: null, postureCapturing: false, postureProgress: 0,
    livePitch: null, savedBaselineAvailable: false, workSeconds: 0, promptCheck: false,
    checkPhase: CheckPhase.idle, checkProgress: 0, checkWindowsDone: 0, checkWindowsValid: 0, checkResult: null,
    checkFailReason: null, liveBpm: 0, lastFatigue: null, checks: [],
  );
}

class FlowEngine {
  GlassesState glasses = GlassesState.unknown;
  UserBaseline? baseline; // saved baseline (loaded from the DB or just created)
  final events = <FlowEvent>[];
  bool dirty = true;

  // ── baseline wizard ──
  BaselineStep bStep = BaselineStep.choose;
  bool wantPpg = true, wantImu = true; // chosen on the first wizard screen
  final _bWins = <HrvWindow>[]; // valid windows only
  int _bDone = 0; // windows finished (valid + rejected)
  HrvBaseline? _pendingHrv;
  String? note;

  // ── PPG window buffer (baseline step 1 + check) ──
  final _ir = <double>[];
  final _pitchWin = <double>[]; // head pitch during the window (fallback motion gate)
  // IMU jerk gate (needs the firmware to send ax/ay/az; scalar jerk of |a| in g/sample)
  double? _prevMag;
  int _jerkN = 0, _jerkBad = 0;
  int _winStartMs = 0; // wall-clock arrival of the window's first packet
  int _winFirstLen = 0; // samples in that first packet
  int? _lastSeq; // last PPG packet number (gap = lost packet)
  int _lastPpgMs = 0;
  int packetsRx = 0, packetsLost = 0;
  bool contact = false;
  double fs = 0; // effective sample rate of the last window (Hz)
  double liveBpm = 0;

  // ── posture capture ──
  bool postureCapturing = false;
  int _postureStartMs = 0;
  final _postureBuf = <double>[];
  double? livePitch;

  // ── work ──
  double workSeconds = 0;
  bool promptCheck = false;
  double _nextPromptSec = workCheckThresholdSec.toDouble();
  int _lastTickMs = 0;
  int _lastWholeSec = 0;

  // ── check ──
  CheckPhase checkPhase = CheckPhase.idle;
  final _cWins = <HrvWindow>[]; // every finished window (valid + rejected)
  int _checkValid = 0;
  FatigueResult? checkResult;
  String? checkFailReason;
  FatigueResult? lastFatigue;
  final checks = <FatigueResult>[];

  static int get _windowSamples => hrvWindowSec * ppgSampleRateHz;

  // ─────────────────────────────────────────────
  // firmware state
  // ─────────────────────────────────────────────
  void onGlassesState(GlassesState g, int nowMs) {
    if (g == glasses) return;
    final prev = glasses;
    glasses = g;
    _clearWindow();
    contact = false;
    postureCapturing = false;
    _lastSeq = null; // firmware flushes the FIFO on state entry; packet numbers keep counting
    packetsRx = 0;
    packetsLost = 0;
    dirty = true;

    switch (g) {
      case GlassesState.baselineCreation:
        bStep = BaselineStep.choose;
        _bWins.clear();
        _bDone = 0;
        _pendingHrv = null;
        note = null;
        _postureBuf.clear();
        break;
      case GlassesState.checkMode:
        _startCheck();
        break;
      case GlassesState.workMode:
        if (prev == GlassesState.checkMode) {
          // keep checkResult on screen until the user presses "continue"
        }
        _lastTickMs = nowMs;
        if (checkPhase != CheckPhase.idle && prev != GlassesState.checkMode) checkPhase = CheckPhase.idle;
        break;
      case GlassesState.unknown:
        break;
    }
  }

  void _startCheck() {
    _cWins.clear();
    _checkValid = 0;
    checkResult = null;
    checkFailReason = null;
    note = null;
    liveBpm = 0;
    if (baseline?.hrv == null) {
      checkPhase = CheckPhase.failed;
      checkFailReason = 'Baseline PPG belum tersedia di aplikasi. Buat baseline PPG terlebih dahulu.';
    } else {
      checkPhase = CheckPhase.measuring;
    }
  }

  // ─────────────────────────────────────────────
  // raw samples
  // ─────────────────────────────────────────────
  bool get _wantsPpg =>
      (glasses == GlassesState.baselineCreation && bStep == BaselineStep.ppg) ||
      (glasses == GlassesState.checkMode && checkPhase == CheckPhase.measuring);

  /// One firmware PPG packet: consecutive IR samples at ~100 Hz.
  void onPpgBatch(PpgBatch b, int nowMs) {
    if (!_wantsPpg) {
      _lastSeq = null;
      return;
    }
    packetsRx++;
    _lastPpgMs = nowMs;
    dirty = true;

    // lost packet(s)? → the window has a hole, start it again
    final last = _lastSeq;
    if (b.seq >= 0) {
      if (last != null && b.seq != last + 1) {
        packetsLost += math.max(1, b.seq - last - 1);
        note = 'Paket PPG hilang — window diulang';
        _clearWindow();
      }
      _lastSeq = b.seq;
    }
    // a completely full packet means the FIFO backed up and samples were dropped
    if (b.ir.length >= ppgBatchMax) {
      note = 'Aliran PPG terlalu padat (sampel mungkin hilang) — window diulang';
      _clearWindow();
      return;
    }

    final ok = b.contact != 'NO_CONTACT' &&
        b.contact != 'SENSOR_ERROR' &&
        b.ir.last >= HrvConfig.contactMinIr;
    if (!ok) {
      if (contact || _ir.isNotEmpty) {
        note = 'Jari terlepas dari sensor — window diulang';
      }
      contact = false;
      _clearWindow();
      return;
    }

    contact = true;
    if (_ir.isEmpty) {
      _winStartMs = nowMs;
      _winFirstLen = b.ir.length;
    }
    _ir.addAll(b.ir);
    if (_ir.length >= _windowSamples) _closeWindow(nowMs);
  }

  /// IMU packet. The IMU stays on during baseline and check windows: pitch feeds the
  /// posture capture / fallback motion gate, accel (if the firmware sends it) feeds
  /// the jerk gate.
  void onImu(ImuReading r, int nowMs) {
    onPitch(r.pitch, nowMs);
    final a = r.accel;
    if (a != null && _wantsPpg && _ir.isNotEmpty) {
      final mag = math.sqrt(a.x * a.x + a.y * a.y + a.z * a.z); // |a| in g
      final prev = _prevMag;
      if (prev != null) {
        _jerkN++;
        if ((mag - prev).abs() > HrvConfig.imuJerkMax) _jerkBad++; // scalar jerk, not a 3-axis norm
      }
      _prevMag = mag;
    }
  }

  void onPitch(double pitch, int nowMs) {
    livePitch = pitch;
    dirty = true;
    if (_wantsPpg && _ir.isNotEmpty) _pitchWin.add(pitch);
    if (postureCapturing) {
      _postureBuf.add(pitch);
      if (nowMs - _postureStartMs >= postureCaptureSec * 1000) _finishPostureCapture(nowMs);
    }
  }

  // ─────────────────────────────────────────────
  // windows
  // ─────────────────────────────────────────────
  void _clearWindow() {
    _ir.clear();
    _pitchWin.clear();
    _prevMag = null;
    _jerkN = 0;
    _jerkBad = 0;
  }

  void _closeWindow(int nowMs) {
    // Effective sample rate from the data: samples received after the first packet over
    // the time since it arrived (≈ 98.6–98.8 Hz on the MAX30102, not exactly 100). Spacing
    // of samples INSIDE the window is then 1/fs (sample index = time axis); packet arrival
    // times are never used per sample because BLE delivers them in bursts.
    final n = _ir.length;
    final elapsed = nowMs - _winStartMs;
    fs = elapsed > 0 ? (n - _winFirstLen) * 1000.0 / elapsed : ppgSampleRateHz.toDouble();

    double? pStd;
    if (_pitchWin.length > 3) {
      final m = _pitchWin.reduce((a, b) => a + b) / _pitchWin.length;
      var v = 0.0;
      for (final p in _pitchWin) {
        v += (p - m) * (p - m);
      }
      pStd = math.sqrt(v / _pitchWin.length);
    }
    final jerkFrac = _jerkN >= HrvConfig.imuMinSamples ? _jerkBad / _jerkN : null;

    HrvWindow w;
    if ((fs - ppgSampleRateHz).abs() > ppgSampleRateHz * ppgRateTolerance) {
      w = HrvWindow.rejected('Laju sampel tidak stabil (${fs.toStringAsFixed(0)} Hz, seharusnya ~$ppgSampleRateHz)',
          fs: fs, samples: n);
    } else {
      w = analyzeHrvWindow(List.of(_ir), fs: fs, pitchStd: pStd, jerkBadFrac: jerkFrac);
    }
    _clearWindow();
    dirty = true;
    if (w.valid) liveBpm = w.meanHr;

    if (glasses == GlassesState.baselineCreation) {
      _onBaselineWindow(w);
    } else if (glasses == GlassesState.checkMode) {
      _onCheckWindow(w);
    }
  }

  void _onBaselineWindow(HrvWindow w) {
    _bDone++;
    if (w.valid) {
      _bWins.add(w);
      note = null;
    } else {
      note = 'Window ditolak: ${w.reason}';
    }
    final invalid = _bDone - _bWins.length;

    // can no longer reach the minimum, or all windows done
    final impossible = invalid > baselineWindowCount - baselineMinValid;
    if (_bDone >= baselineWindowCount || impossible) {
      if (_bWins.length >= baselineMinValid) {
        _pendingHrv = HrvBaseline.fromWindows(_bWins);
        note = null;
        if (wantImu) {
          bStep = BaselineStep.posture;
        } else {
          // PPG-only baseline: nothing else to capture, save it now.
          bStep = BaselineStep.saving;
          events.add(FlowEvent(FlowEventType.baselineReady,
              baseline: UserBaseline(hrv: _pendingHrv, at: DateTime.now())));
        }
      } else {
        // baseline rejected → nothing is saved, the user repeats the measurement
        note = 'Baseline belum valid (${_bWins.length} dari $baselineWindowCount window valid, '
            'minimal $baselineMinValid). Ulangi pengukuran baseline.';
        _bWins.clear();
        _bDone = 0;
        _pendingHrv = null;
      }
    }
  }

  void _onCheckWindow(HrvWindow w) {
    _cWins.add(w);
    if (w.valid) {
      _checkValid++;
      note = null;
    } else {
      note = 'Window ditolak: ${w.reason}';
    }

    final b = baseline?.hrv;
    if (b == null) {
      _failCheck('Baseline PPG belum tersedia di aplikasi.');
      return;
    }

    final done = _cWins.length;
    final remaining = checkWindowCount - done;
    if (done >= checkWindowCount) {
      final res = evaluateCheck(b, _cWins);
      if (res != null) {
        checkResult = res;
        lastFatigue = res;
        checks.add(res);
        checkPhase = CheckPhase.done;
        events.add(FlowEvent(FlowEventType.checkDone, result: res));
      } else {
        _failCheck('Pengukuran tidak valid ($_checkValid dari $checkWindowCount window valid, '
            'minimal $checkMinValid). Tempel ulang jari dan coba lagi.');
      }
    } else if (_checkValid + remaining < checkMinValid) {
      // cannot reach the minimum any more → stop early
      _failCheck('Pengukuran tidak valid ($_checkValid dari $checkWindowCount window valid, '
          'minimal $checkMinValid). Tempel ulang jari dan coba lagi.');
    }
  }

  void _failCheck(String why) {
    checkPhase = CheckPhase.failed;
    checkFailReason = why;
  }

  // ─────────────────────────────────────────────
  // posture capture (baseline step 2)
  // ─────────────────────────────────────────────
  void startPostureCapture(int nowMs) {
    if (glasses != GlassesState.baselineCreation || bStep != BaselineStep.posture) return;
    postureCapturing = true;
    _postureStartMs = nowMs;
    _postureBuf.clear();
    note = null;
    dirty = true;
  }

  void _finishPostureCapture(int nowMs) {
    postureCapturing = false;
    dirty = true;
    final n = _postureBuf.length;
    if (n < 10) {
      note = 'Data postur dari kacamata terlalu sedikit — coba lagi.';
      return;
    }
    final mean = _postureBuf.reduce((a, b) => a + b) / n;
    var v = 0.0;
    for (final p in _postureBuf) {
      v += (p - mean) * (p - mean);
    }
    final std = math.sqrt(v / n);
    if (std > postureMaxStdDeg) {
      note = 'Kepala bergerak (±${std.toStringAsFixed(1)}°) — duduk tegak dan diam, lalu ulangi.';
      return;
    }
    final hrv = wantPpg ? _pendingHrv : null;
    if (wantPpg && hrv == null) {
      note = 'Baseline HRV belum lengkap.';
      return;
    }
    bStep = BaselineStep.saving;
    note = null;
    events.add(FlowEvent(FlowEventType.baselineReady,
        baseline: UserBaseline(thetaRef: mean, hrv: hrv, at: DateTime.now())));
  }

  // ─────────────────────────────────────────────
  // periodic
  // ─────────────────────────────────────────────
  /// Call about once per second (more often is fine).
  void tick(int nowMs, {required bool connected}) {
    final dt = _lastTickMs == 0 ? 0.0 : (nowMs - _lastTickMs) / 1000.0;
    _lastTickMs = nowMs;

    if (glasses == GlassesState.workMode && connected) {
      workSeconds += dt.clamp(0.0, 2.0);
      if (!promptCheck && baseline?.hrv != null && workSeconds >= _nextPromptSec) {
        promptCheck = true;
        events.add(const FlowEvent(FlowEventType.promptCheck));
      }
      if (workSeconds.floor() != _lastWholeSec) {
        _lastWholeSec = workSeconds.floor();
        dirty = true;
      }
    }

    if (_wantsPpg) {
      // watchdog: the PPG stream stopped in the middle of a window
      if (_ir.isNotEmpty && _lastPpgMs > 0 && nowMs - _lastPpgMs > 1500) {
        note = 'Data PPG berhenti — window diulang';
        _clearWindow();
      }
      dirty = true; // keeps the progress bar moving
    }
    if (postureCapturing && nowMs - _postureStartMs > postureCaptureSec * 3000) {
      postureCapturing = false;
      note = 'Tidak ada data postur dari kacamata — coba lagi.';
      dirty = true;
    }
  }

  // ─────────────────────────────────────────────
  // user actions
  // ─────────────────────────────────────────────
  /// First wizard screen → start recording the chosen parts.
  /// [ppg] = HRV baseline (6 windows), [imu] = upright-posture capture. At least one.
  void beginBaseline({required bool ppg, required bool imu}) {
    if (glasses != GlassesState.baselineCreation || (!ppg && !imu)) return;
    wantPpg = ppg;
    wantImu = imu;
    _clearWindow();
    _bWins.clear();
    _bDone = 0;
    _pendingHrv = null;
    _postureBuf.clear();
    postureCapturing = false;
    note = null;
    bStep = ppg ? BaselineStep.ppg : BaselineStep.posture;
    dirty = true;
  }

  /// Back button inside the wizard: discard this run's progress, return to the choice.
  void backToChoose() {
    if (glasses != GlassesState.baselineCreation) return;
    _clearWindow();
    _bWins.clear();
    _bDone = 0;
    _pendingHrv = null;
    _postureBuf.clear();
    postureCapturing = false;
    note = null;
    bStep = BaselineStep.choose;
    dirty = true;
  }

  /// Saving the baseline failed: let the user try again.
  void baselineSaveFailed() {
    bStep = BaselineStep.choose;
    note = 'Baseline gagal disimpan. Coba lagi.';
    dirty = true;
  }

  /// Back button during a fatigue check: leave CHECK_MODE without resetting Timer_D
  /// (the app also writes cmd 1). Asks again after the snooze time.
  void cancelCheck() {
    _clearWindow();
    _cWins.clear();
    _checkValid = 0;
    checkPhase = CheckPhase.idle;
    checkResult = null;
    checkFailReason = null;
    note = null;
    promptCheck = false;
    _nextPromptSec = workSeconds + checkSnoozeMin * 60;
    dirty = true;
  }

  void markBaselineSaved(UserBaseline b) {
    baseline = b;
    bStep = BaselineStep.done;
    dirty = true;
  }

  void acceptPrompt() {
    promptCheck = false;
    dirty = true;
  }

  void declinePrompt() {
    promptCheck = false;
    _nextPromptSec = workSeconds + checkSnoozeMin * 60;
    dirty = true;
  }

  /// User chose "rest now / continue" after a check (the app also writes cmd 1).
  /// Timer_D is reset.
  void continueWork() {
    workSeconds = 0;
    _lastWholeSec = 0;
    _nextPromptSec = workCheckThresholdSec.toDouble();
    promptCheck = false;
    checkPhase = CheckPhase.idle;
    checkResult = null;
    checkFailReason = null;
    dirty = true;
  }

  void restartCheck() {
    _clearWindow();
    _startCheck();
    dirty = true;
  }

  /// New monitoring session: forget this session's progress, keep the saved baseline.
  void resetSession() {
    glasses = GlassesState.unknown;
    _clearWindow();
    _bWins.clear();
    _bDone = 0;
    _pendingHrv = null;
    bStep = BaselineStep.choose;
    wantPpg = true;
    wantImu = true;
    note = null;
    contact = false;
    postureCapturing = false;
    livePitch = null;
    workSeconds = 0;
    _lastWholeSec = 0;
    _nextPromptSec = workCheckThresholdSec.toDouble();
    promptCheck = false;
    checkPhase = CheckPhase.idle;
    _cWins.clear();
    _checkValid = 0;
    checkResult = null;
    checkFailReason = null;
    lastFatigue = null;
    checks.clear();
    liveBpm = 0;
    _lastSeq = null;
    packetsRx = 0;
    packetsLost = 0;
    events.clear();
    dirty = true;
  }

  // ─────────────────────────────────────────────
  FlowSnapshot snapshot(int nowMs) {
    dirty = false;
    final winElapsed = (_ir.length / _windowSamples).clamp(0.0, 1.0);
    final checkProg = checkPhase == CheckPhase.done
        ? 1.0
        : ((_cWins.length + (checkPhase == CheckPhase.measuring ? winElapsed : 0)) / checkWindowCount)
            .clamp(0.0, 1.0);
    return FlowSnapshot(
      glasses: glasses,
      bStep: bStep,
      wantPpg: wantPpg,
      wantImu: wantImu,
      bWindowsValid: _bWins.length,
      bWindowsDone: _bDone,
      winProgress: winElapsed.toDouble(),
      contact: contact,
      fs: fs,
      ppgPackets: packetsRx,
      ppgLost: packetsLost,
      note: note,
      postureCapturing: postureCapturing,
      postureProgress: postureCapturing
          ? ((nowMs - _postureStartMs) / (postureCaptureSec * 1000)).clamp(0.0, 1.0)
          : 0,
      livePitch: livePitch,
      savedBaselineAvailable: baseline?.hrv != null, // = a PPG baseline exists (needed for checks)
      workSeconds: workSeconds.floor(),
      promptCheck: promptCheck,
      checkPhase: checkPhase,
      checkProgress: checkProg.toDouble(),
      checkWindowsDone: _cWins.length,
      checkWindowsValid: _checkValid,
      checkResult: checkResult,
      checkFailReason: checkFailReason,
      liveBpm: liveBpm,
      lastFatigue: lastFatigue,
      checks: List.unmodifiable(checks),
    );
  }
}
