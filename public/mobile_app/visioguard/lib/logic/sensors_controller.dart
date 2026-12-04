import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ble/ble_service.dart';
import '../ble/glasses_link.dart';
import '../ble/sim_glasses.dart';
import '../core/constants.dart';
import '../data/baseline_repo.dart';
import '../data/models.dart';
import '../data/parsers.dart';
import '../data/session_repo.dart';
import 'alerts.dart';
import 'background_service.dart';
import 'flow_engine.dart';
import 'ppg_engine.dart';
import 'providers.dart';
import 'sensors_state.dart';
import 'session_summary.dart';
import 'calibration.dart' show UserBaseline, fatigueIndexOf, PostureLevel;

class SensorsController extends Notifier<SensorsState> {
  late GlassesLink _link;
  late SessionRepo _repo;
  late AlertEngine _alerts;

  final _baselineRepo = BaselineRepo();
  final FlowEngine _flow = FlowEngine();
  final PpgEngine ppgEngine = PpgEngine(); // used by the Oscilloscope UI

  SensorsState _d = SensorsState.initial();
  bool _dirty = false;
  final _subs = <StreamSubscription>[];
  Timer? _uiTimer, _writeTimer, _reconnectTimer;

  int? _sessionId;
  DateTime? _sessionStart;
  int _gen = 0;
  Future<void>? _ending; // makes _endPersistence idempotent
  bool _wasConnected = false;
  bool _keptAlive = false;
  int _lastSafeMs = 0;
  double _lastIr = 0;

  // session statistics (sampled with the 500 ms writer)
  double _distSum = 0;
  int _distN = 0, _postureGood = 0, _postureN = 0;

  @override
  SensorsState build() {
    _repo = ref.read(sessionRepoProvider);
    final notify = ref.read(notificationServiceProvider);

    // Every popup is also stored in the in-app notification list.
    _alerts = AlertEngine((title, body) {
      notify.show(title, body);
      final at = DateTime.now();
      _set((s) => s.copyWith(
            notifications: [
              AppNotification(at.microsecondsSinceEpoch, 'warning', body, at),
              ...s.notifications,
            ].take(maxNotifications).toList(),
          ), now: true);
    });

    _link = ref.read(bleProvider);
    _listenLink();

    _uiTimer = Timer.periodic(const Duration(milliseconds: 66), (_) => _tick());

    // Load the saved baseline so posture / alerts / 3D head work after a restart.
    _baselineRepo.load().then((b) {
      if (b == null) return;
      _flow.baseline = b; // the engine needs it for fatigue checks + the prompt
      _set((s) => s.copyWith(baseline: b, flow: _flow.snapshot(DateTime.now().millisecondsSinceEpoch)),
          now: true);
    }).catchError((e) => debugPrint('baseline load failed: $e'));

    ref.onDispose(() {
      for (final s in _subs) {
        s.cancel();
      }
      _uiTimer?.cancel();
      _writeTimer?.cancel();
      _reconnectTimer?.cancel();
      if (_link is SimGlasses) _link.dispose();
      BackgroundService.stop();
    });

    return _d = SensorsState.initial();
  }

  void _listenLink() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    _subs.addAll([
      _link.imu.listen(_onImu),
      _link.tof.listen(_onTof),
      _link.ppg.listen(_onPpg),
      _link.state.listen(_onState),
      _link.link.listen(_onLinkChange),
    ]);
  }

  void _set(SensorsState Function(SensorsState) f, {bool now = false}) {
    _d = f(_d);
    if (now) {
      _dirty = false;
      state = _d;
    } else {
      _dirty = true;
    }
  }

  // ── Sensor handlers ──
  void _onImu(String raw) {
    final p = parseBleImu(raw);
    if (p == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    _flow.onImu(p, now); // pitch + (optional) accel for the HRV motion gate
    _set((s) => s.copyWith(
          imu: s.imu.copyWith(fhpStatus: p.fhpStatus),
          pitchOverride: p.pitch,
        ));
  }

  void _onTof(String raw) {
    final p = parseBleTof(raw);
    if (p != null) _set((s) => s.copyWith(tof: p));
  }

  void _onPpg(String raw) {
    final batch = parseBlePpgBatch(raw);
    if (batch == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    _flow.onPpgBatch(batch, now); // HRV analysis
    ppgEngine.pushBatch(batch.ir, batch.contact, now); // oscilloscope
    _lastIr = batch.ir.last;
  }

  void _onState(GlassesState g) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _flow.onGlassesState(g, now);
    _set((s) => s.copyWith(flow: _flow.snapshot(now)));
  }

  // ── Connection & offline logic ──
  void _onLinkChange(BleLink l) {
    _set((s) => s.copyWith(link: l), now: true);

    if (l == BleLink.connected) {
      _wasConnected = true;
      if (_d.reconnecting || _d.offline) {
        _reconnectTimer?.cancel();
        _set((s) => s.copyWith(reconnecting: false, offline: false), now: true);
      }
      // resume recording after an automatic reconnect
      if (_sessionId != null && _writeTimer == null) _startWriter();
    } else if (l == BleLink.disconnected) {
      if (_wasConnected && !_link.wasUserDisconnect) {
        // unexpected drop → offline mode, stop writing stale rows, retry
        _wasConnected = false;
        _writeTimer?.cancel();
        _writeTimer = null;
        _set((s) => s.copyWith(offline: true, reconnecting: true, reconnectLeftSec: reconnectWindowSec),
            now: true);
        _startReconnectCountdown();
        _link.reconnect().catchError((_) {});
      } else if (_wasConnected) {
        _wasConnected = false;
        _endPersistence();
      }
    }
  }

  void _startReconnectCountdown() {
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!_d.reconnecting) {
        t.cancel();
        return;
      }
      final left = reconnectWindowSec - t.tick;
      if (left <= 0) {
        t.cancel();
        _set((s) => s.copyWith(reconnecting: false), now: true);
        _endPersistence(); // gave up: close the session
      } else {
        _set((s) => s.copyWith(reconnectLeftSec: left));
        // retry every 10 s if the previous attempt already failed
        if (t.tick % 10 == 0 && _d.link == BleLink.disconnected) {
          _link.reconnect().catchError((_) {});
        }
      }
    });
  }

  // ── UI actions ──
  Future<void> connectBle() async {
    if (_d.isConnecting) return;
    if (_d.simulating) await disconnectBle(); // stop the sim before switching
    if (_link is SimGlasses) {
      _link.dispose();
      _link = ref.read(bleProvider);
      _listenLink();
    }
    _set((s) => s.copyWith(bleError: null, offline: false, simulating: false), now: true);
    _flow.resetSession(); // before connect(): connect() already delivers the glasses' state
    ppgEngine.reset();
    try {
      await _link.connect();
      await _beginPersistence('ble');
    } catch (e) {
      _set((s) => s.copyWith(bleError: e.toString()), now: true);
    }
  }

  Future<void> disconnectBle() async {
    _reconnectTimer?.cancel();
    await _link.disconnect();
    ppgEngine.reset();
    await _endPersistence();
    // back to a clean state so AppShell leaves wizard / check screens
    _flow.resetSession();
    _set((s) => s.copyWith(
          offline: false,
          reconnecting: false,
          simulating: false,
          flow: _flow.snapshot(DateTime.now().millisecondsSinceEpoch),
          tof: Tof.initial,
          pitchOverride: null,
          safeSeconds: 0,
        ), now: true);
  }

  void toggleConnection() {
    _d.connected ? disconnectBle() : connectBle();
  }

  Future<void> toggleSimulation() async {
    if (_d.connected || _d.isConnecting) return;

    if (_d.simulating) {
      await disconnectBle();
    } else {
      _link = SimGlasses();
      _listenLink();
      _set((s) => s.copyWith(simulating: true, offline: false, bleError: null), now: true);
      _flow.resetSession();
      ppgEngine.reset();
      await _link.connect();
      await _beginPersistence('simulate');
    }
  }

  Future<void> reset() async {
    await disconnectBle();
    ppgEngine.reset();
    _flow.resetSession();
  }

  void clearSummary() => _set((s) => s.copyWith(summary: null), now: true);

  // ── Commands (flow) ──
  Future<void> acceptCheckPrompt() async {
    _flow.acceptPrompt();
    await _link.sendCommand(GlassCmd.checkMode);
  }

  void declineCheckPrompt() => _flow.declinePrompt();

  Future<void> continueWorking() async {
    _flow.continueWork();
    await _link.sendCommand(GlassCmd.workMode);
  }

  /// Wizard, first screen: record the chosen baseline part(s).
  void beginBaseline({required bool ppg, required bool imu}) {
    _flow.beginBaseline(ppg: ppg, imu: imu);
    _set((s) => s.copyWith(flow: _flow.snapshot(DateTime.now().millisecondsSinceEpoch)), now: true);
  }

  /// Wizard back button: drop this run's progress and return to the choice screen.
  void backToBaselineChoice() {
    _flow.backToChoose();
    _set((s) => s.copyWith(flow: _flow.snapshot(DateTime.now().millisecondsSinceEpoch)), now: true);
  }

  /// Skip the wizard and use the baseline saved on the phone (glasses → WORK_MODE).
  Future<void> useSavedBaseline() async {
    if (_d.baseline == null) return;
    await _link.sendCommand(GlassCmd.workMode);
  }

  /// Check-mode back button: abandon the check, back to WORK_MODE (Timer_D kept).
  Future<void> cancelCheck() async {
    _flow.cancelCheck();
    _set((s) => s.copyWith(flow: _flow.snapshot(DateTime.now().millisecondsSinceEpoch)), now: true);
    try {
      await _link.sendCommand(GlassCmd.workMode);
    } catch (e) {
      debugPrint('cancelCheck: $e');
    }
  }

  void startPostureCapture() {
    _flow.startPostureCapture(DateTime.now().millisecondsSinceEpoch);
    _set((s) => s.copyWith(flow: _flow.snapshot(DateTime.now().millisecondsSinceEpoch)), now: true);
  }

  void restartCheck() {
    _flow.restartCheck();
    _set((s) => s.copyWith(flow: _flow.snapshot(DateTime.now().millisecondsSinceEpoch)), now: true);
  }

  // ── Periodic tick (66 ms) ──
  void _tick() {
    final now = DateTime.now().millisecondsSinceEpoch;
    _flow.tick(now, connected: _d.live); // sim counts as live too

    if (_flow.dirty) {
      _set((s) => s.copyWith(flow: _flow.snapshot(now)));
    }

    // foreground service follows keepAlive
    final ka = _d.keepAlive;
    if (ka != _keptAlive) {
      _keptAlive = ka;
      ka ? BackgroundService.start() : BackgroundService.stop();
    }

    // safe-distance timer: +1 once per second
    if (now - _lastSafeMs >= 1000) {
      _lastSafeMs = now;
      final safe = _d.live && _d.glasses == GlassesState.workMode && _d.tof.distanceCm >= safeMinCm;
      final next = safe ? _d.safeSeconds + 1 : 0;
      if (next != _d.safeSeconds) _set((s) => s.copyWith(safeSeconds: next));
    }

    // heart rate / fatigue for the history tables (from the HRV pipeline)
    final bpm = _d.flow.liveBpm;
    final res = _d.flow.lastFatigue;
    final fi = res != null ? fatigueIndexOf(res) : 0.0;
    final fs = res == null ? 'UNKNOWN' : (res.fatigued ? 'FATIGUED' : 'FRESH');
    final p = _d.ppg;
    final changed = (bpm - p.hrBpm).abs() > 0.01 || fi != p.fatigueIndex || fs != p.fatigueStatus;
    final newPpg = Ppg(
      hrBpm: bpm,
      fatigueIndex: fi,
      fatigueStatus: fs,
      irRaw: _lastIr.round(),
      redRaw: 0,
      hrDetectable: bpm > 0,
    );
    if (changed) {
      _set((s) => s.copyWith(ppg: newPpg));
    } else {
      _d = _d.copyWith(ppg: newPpg); // keep irRaw fresh without a UI rebuild
    }

    // flow events: baseline ready → save, publish to state, unlock WORK_MODE
    if (_flow.events.isNotEmpty) {
      final events = List.of(_flow.events);
      _flow.events.clear();
      for (final e in events) {
        if (e.type == FlowEventType.baselineReady && e.baseline != null) {
          // Merge with what is already saved: recording only one part keeps the other.
          final fresh = e.baseline!;
          final old = _flow.baseline ?? _d.baseline;
          final b = UserBaseline(
            thetaRef: fresh.thetaRef ?? old?.thetaRef,
            hrv: fresh.hrv ?? old?.hrv,
            at: fresh.at,
          );
          _baselineRepo.save(b).then((_) {
            _set((s) => s.copyWith(baseline: b), now: true);
            _flow.markBaselineSaved(b);
            return _link.sendCommand(GlassCmd.workMode);
          }).catchError((err) {
            debugPrint('baseline save failed: $err');
            _flow.baselineSaveFailed();
            _set((s) => s.copyWith(flow: _flow.snapshot(DateTime.now().millisecondsSinceEpoch)), now: true);
          });
        }
      }
    }

    // Alerts. "Bad posture" only above the early-warning band so the two
    // posture notifications never overlap (10–20° warns, >20° is bad).
    final dev = _d.posture.calibrated ? _d.posture.deltaDeg.abs() : null;
    final badPosture = _d.live &&
        _d.posture.isBad &&
        (dev == null || dev > imuWarnMaxDeg);
    _alerts.update(
      live: _d.live && _d.glasses == GlassesState.workMode,
      distanceCm: _d.tof.distanceCm,
      badPosture: badPosture,
      ppgAlert: null,
      imuDeviation: dev,
    );

    if (_dirty) {
      _dirty = false;
      state = _d;
    }
  }

  // ── Persistence ──
  void _startWriter() {
    _writeTimer?.cancel();
    _writeTimer = Timer.periodic(const Duration(milliseconds: 500), (_) async {
      final id = _sessionId;
      if (id == null) return;
      if (_d.glasses == GlassesState.workMode) {
        if (_d.tof.distanceCm > 0) {
          _distSum += _d.tof.distanceCm;
          _distN++;
        }
        if (_d.posture.level != PostureLevel.unknown) {
          _postureN++;
          if (!_d.posture.isBad) _postureGood++;
        }
      }
      try {
        await _repo.insertTick(id, _d);
      } catch (e) {
        debugPrint('insertTick failed: $e');
      }
    });
  }

  Future<void> _beginPersistence(String mode) async {
    if (_sessionId != null) return; // already recording (e.g. resumed after reconnect)
    _writeTimer?.cancel();
    final gen = ++_gen;
    _distSum = 0;
    _distN = 0;
    _postureGood = 0;
    _postureN = 0;
    int id;
    try {
      id = await _repo.startSession(mode);
    } catch (e) {
      _set((s) => s.copyWith(bleError: 'Database error'), now: true);
      return;
    }
    if (gen != _gen) {
      // monitoring ended while the row was being created → close it right away
      try {
        await _repo.endSession(id);
      } catch (_) {}
      return;
    }
    _sessionId = id;
    _sessionStart = DateTime.now();
    _startWriter();
  }

  Future<void> _endPersistence() => _ending ??= _doEnd().whenComplete(() => _ending = null);

  Future<void> _doEnd() async {
    _gen++;
    _writeTimer?.cancel();
    _writeTimer = null;
    final id = _sessionId;
    if (id == null) return;
    _sessionId = null;

    final sum = SessionSummary(
      sessionId: id,
      start: _sessionStart ?? DateTime.now(),
      end: DateTime.now(),
      workSeconds: _d.flow.workSeconds,
      avgDistanceCm: _distN > 0 ? _distSum / _distN : null,
      goodPosturePct: _postureN > 0 ? _postureGood * 100 / _postureN : null,
      checks: _d.flow.checks,
    );
    try {
      await _repo.endSession(id);
    } catch (e) {
      debugPrint('endSession failed: $e');
    }
    _set((s) => s.copyWith(summary: sum), now: true);
  }
}

final sensorsProvider = NotifierProvider<SensorsController, SensorsState>(SensorsController.new);
