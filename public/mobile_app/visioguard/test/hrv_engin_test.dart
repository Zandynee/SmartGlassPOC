import 'package:flutter_test/flutter_test.dart';
import 'package:visioguard/logic/hrv_engine.dart';
import 'package:visioguard/ble/sim_glasses.dart';

void main() {
  test('HRV Engine rejects flat signal', () {
    final flat = List<double>.filled(6000, 100000); // 60s @ 100Hz
    final window = analyzeHrvWindow(flat, fs: 100);
    
    expect(window.valid, isFalse);
    expect(window.reason, contains('Sinyal datar'));
  });

  test('HRV Engine computes valid metrics from synthetic PPG', () {
    final synth = PpgSynth(42);
    final ir = <double>[];
    
    // Generate 60 seconds of healthy synthetic data (10ms steps = 100Hz)
    for (int i = 0; i < 6000; i++) {
      ir.add(synth.next(10));
    }

    final window = analyzeHrvWindow(ir, fs: 100);
    
    expect(window.valid, isTrue);
    expect(window.meanHr, inInclusiveRange(60, 90));
    expect(window.sdnn, greaterThan(0));
    expect(window.rmssd, greaterThan(0));
  });

  test('HRV Engine rejects high motion', () {
    final synth = PpgSynth();
    final ir = List.generate(6000, (_) => synth.next(10));
    
    final window = analyzeHrvWindow(ir, fs: 100, pitchStd: 8.0); // > motionMaxPitchStd (6.0)
    
    expect(window.valid, isFalse);
    expect(window.reason, contains('Gerakan terdeteksi'));
  });
}