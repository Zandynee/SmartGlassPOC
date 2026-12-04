// Virtual glasses: the same hierarchical state machine as the firmware, so the
// whole app (wizard, work mode, fatigue check) can be tried without hardware.
//
//   start()            → BASELINE_CREATION   (PPG @ 100 Hz + IMU)
//   sendCommand(1)     → WORK_MODE           (ToF + IMU, PPG "asleep")
//   sendCommand(2)     → CHECK_MODE          (PPG + IMU, ToF "asleep")
//
// Payloads copy the real firmware (project_firmware.ino):
//   imu  {"pitch_deg":x,"fhp_status":"NORMAL|WARNING|CRITICAL"}      every 100 ms
//   tof  {"distance_cm":x,"status":"OK|TOO_CLOSE|OUT_OF_RANGE"}     every 200 ms
//   ppg  {"s":n,"ir":[10 samples @100 Hz],"contact_status":"CONTACT"} every 100 ms
//
// Every second CHECK shows reduced HRV (a "tired" user) so both outcomes can be
// seen. Emits raw JSON strings like the real firmware.

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'glasses_link.dart';

/// Synthetic raw reflective PPG (IR): dips at each pulse (negative skew), with
/// beat-to-beat variability. Used by SimGlasses and by the unit test.
class PpgSynth {
  final math.Random _rnd;
  PpgSynth([int? seed]) : _rnd = math.Random(seed);

  double _phaseMs = 0;
  double _ibi = 820;
  double _slow = 0; // slow respiratory-like drift of the IBI
  bool lowVariability = false; // true → "tired" HRV

  double _gauss() {
    final u1 = 1 - _rnd.nextDouble(), u2 = _rnd.nextDouble();
    return math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * u2);
  }

  double _nextIbi() {
    _slow = 0.85 * _slow + 0.15 * _gauss();
    final sd = lowVariability ? 6.0 : 38.0;
    final slowAmp = lowVariability ? 4.0 : 30.0;
    return (820 + slowAmp * _slow * 2 + sd * _gauss()).clamp(500.0, 1200.0).toDouble();
  }

  static double _shape(double ph) {
    final sys = math.exp(-math.pow((ph - 0.20) * 9.0, 2));
    final dic = 0.35 * math.exp(-math.pow((ph - 0.48) * 14.0, 2));
    return sys + dic;
  }

  /// Advance [dtMs] and return the next raw IR value.
  double next(double dtMs) {
    _phaseMs += dtMs;
    if (_phaseMs >= _ibi) {
      _phaseMs -= _ibi;
      _ibi = _nextIbi();
    }
    final v = 100000 - 14000 * _shape(_phaseMs / _ibi) + 150 * _gauss();
    return v;
  }
}

class SimGlasses implements GlassesLink {
  final _imu = StreamController<String>.broadcast();
  final _tof = StreamController<String>.broadcast();
  final _ppg = StreamController<String>.broadcast();
  final _state = StreamController<GlassesState>.broadcast();
  final _link = StreamController<BleLink>.broadcast();

  Timer? _imuT, _tofT, _ppgT;
  GlassesState _g = GlassesState.unknown;
  final _synth = PpgSynth();
  final _rnd = math.Random();
  final _clock = Stopwatch();
  bool _tiredNext = false;
  int _seq = 0; // PPG packet counter — like the firmware it keeps counting across states
  /// Test hook: drop every Nth PPG packet (0 = never) to exercise packet-loss handling.
  int dropEveryNthPpg = 0;

  @override
  Stream<String> get imu => _imu.stream;
  @override
  Stream<String> get tof => _tof.stream;
  @override
  Stream<String> get ppg => _ppg.stream;
  @override
  Stream<GlassesState> get state => _state.stream;
  @override
  Stream<BleLink> get link => _link.stream;
  @override
  bool get wasUserDisconnect => true;

  bool get running => _g != GlassesState.unknown;

  /// Power on: the firmware starts in BASELINE_CREATION.
  void start() {
    if (running) return;
    _clock
      ..reset()
      ..start();
    _tiredNext = false;
    _setState(GlassesState.baselineCreation);
  }

  void stop() {
    _imuT?.cancel();
    _tofT?.cancel();
    _ppgT?.cancel();
    _imuT = _tofT = _ppgT = null;
    _g = GlassesState.unknown;
    _clock.stop();
  }

  void _setState(GlassesState g) {
    _g = g;
    _imuT?.cancel();
    _tofT?.cancel();
    _ppgT?.cancel();
    _tofT = _ppgT = null;

    // IMU streams in every state
    _imuT = Timer.periodic(const Duration(milliseconds: 100), (_) => _emitImu());

    if (g == GlassesState.workMode) {
      _tofT = Timer.periodic(const Duration(milliseconds: 200), (_) => _emitTof());
    } else if (g == GlassesState.baselineCreation || g == GlassesState.checkMode) {
      _synth.lowVariability = g == GlassesState.checkMode && _tiredNext;
      _ppgT = Timer.periodic(const Duration(milliseconds: 100), (_) {
        final ir = [for (var i = 0; i < 10; i++) _synth.next(10).round()]; // 10 samples = 100 ms @ 100 Hz
        final seq = _seq++;
        if (dropEveryNthPpg > 0 && seq % dropEveryNthPpg == 0) return; // simulated lost packet
        _ppg.add(jsonEncode({'s': seq, 'ir': ir, 'contact_status': 'CONTACT'}));
      });
    }
    _state.add(g);
  }

  void _emitImu() {
    final t = _clock.elapsedMilliseconds / 1000.0;
    var pitch = 3 + 4 * math.sin(2 * math.pi * t / 25) + 0.4 * (_rnd.nextDouble() - 0.5);
    // forward-head excursion for 10 s out of every 60 s while working
    if (_g == GlassesState.workMode && (t % 60) > 45 && (t % 60) < 55) pitch += 24;
    // the firmware classifies |pitch| on its own (15° / 30°), independent of the app's baseline
    final a = pitch.abs();
    final status = a >= 30 ? 'CRITICAL' : (a >= 15 ? 'WARNING' : 'NORMAL');
    _imu.add(jsonEncode({'pitch_deg': double.parse(pitch.toStringAsFixed(1)), 'fhp_status': status}));
  }

  void _emitTof() {
    final t = _clock.elapsedMilliseconds / 1000.0;
    var d = 55 + 10 * math.sin(2 * math.pi * t / 40) + 2 * (_rnd.nextDouble() - 0.5);
    if ((t % 90) > 70 && (t % 90) < 76) d = 22; // leaned in close for a few seconds
    final status = d > 120 ? 'OUT_OF_RANGE' : (d < 30 ? 'TOO_CLOSE' : 'OK');
    _tof.add(jsonEncode({'distance_cm': double.parse(d.toStringAsFixed(1)), 'status': status}));
  }

  @override
  Future<void> sendCommand(int cmd) async {
    if (!running) return;
    if (cmd == GlassCmd.workMode) {
      _setState(GlassesState.workMode);
    } else if (cmd == GlassCmd.checkMode) {
      _tiredNext = !_tiredNext; // alternate: fresh, tired, fresh, …
      _setState(GlassesState.checkMode);
    }
  }

  // The virtual link never drops by itself.
  @override
  Future<void> connect() async => start();
  @override
  Future<void> reconnect() async => start();
  @override
  Future<void> disconnect() async => stop();

  @override
  void dispose() {
    stop();
    _imu.close();
    _tof.close();
    _ppg.close();
    _state.close();
    _link.close();
  }
}
