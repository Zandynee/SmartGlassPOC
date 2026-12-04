// Port of useDesktopAlerts.js. Call update() periodically (the controller does
// it every ~66 ms). Each alert re-arms after its condition clears and is
// rate-limited by cooldownMs.
//
// Alerts: too close to the screen · bad posture · head deviation 10–20° from
// the calibration baseline (early warning) · abnormal heart rate / fatigue ·
// screen-time break reminder (see restReminderMs in core/constants.dart).

import '../core/constants.dart';

class AlertEngine {
  static const tooCloseCm = 20.0;
  static const badPostureMs = 2000;
  static const cooldownMs = 30000;

  final void Function(String title, String body) notify;
  AlertEngine(this.notify);

  int _lastClose = 0, _lastPosture = 0, _lastPpg = 0, _lastImuWarn = 0;
  bool _closeArmed = true, _ppgArmed = true, _postureFired = false, _imuWarnFired = false;
  int? _badSince, _imuWarnSince, _liveSince;

  void update({
    required bool live,
    required double distanceCm,
    required bool badPosture,
    required String? ppgAlert,
    double? imuDeviation, // largest |Δ| from the baseline in degrees; null = not calibrated
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;

    // Too close to the screen: alert on entering the zone
    final tooClose = live && distanceCm.isFinite && distanceCm > 0 && distanceCm < tooCloseCm;
    if (!tooClose) {
      _closeArmed = true;
    } else if (_closeArmed && now - _lastClose > cooldownMs) {
      _closeArmed = false;
      _lastClose = now;
      notify('VisioGuard',
          'Terlalu dekat dengan layar (${distanceCm.round()} cm). Jaga jarak minimal ${tooCloseCm.round()} cm.');
    }

    // Bad posture: alert once it persists for 2 s
    if (!(live && badPosture)) {
      _badSince = null;
      _postureFired = false;
    } else {
      _badSince ??= now;
      if (!_postureFired &&
          now - _badSince! >= badPostureMs &&
          now - _lastPosture > cooldownMs) {
        _postureFired = true;
        _lastPosture = now;
        notify('VisioGuard', 'Postur kepala menyimpang dari posisi kalibrasi. Tegakkan kepala Anda.');
      }
    }

    // Head deviation 10–20° from calibration: warn once it persists for 2 s
    final dev = imuDeviation ?? double.nan;
    final inBand = live && dev.isFinite && dev >= imuWarnMinDeg && dev <= imuWarnMaxDeg;
    if (!inBand) {
      _imuWarnSince = null;
      _imuWarnFired = false;
    } else {
      _imuWarnSince ??= now;
      if (!_imuWarnFired &&
          now - _imuWarnSince! >= badPostureMs &&
          now - _lastImuWarn > cooldownMs) {
        _imuWarnFired = true;
        _lastImuWarn = now;
        notify('VisioGuard: peringatan postur',
            'Kepala Anda bergeser ±${dev.round()}° dari posisi kalibrasi. Luruskan kembali sebelum menjadi kebiasaan.');
      }
    }

    // Screen-time break reminder: says 20 menit, fires every restReminderMs
    // (2 min while debugRestReminder is true).
    if (!live) {
      _liveSince = null;
    } else {
      _liveSince ??= now;
      if (now - _liveSince! >= restReminderMs) {
        _liveSince = now;
        notify('VisioGuard: waktunya istirahat',
            'Anda sudah menatap layar selama $restReminderLabelMin menit. Istirahatkan mata: lihat objek sejauh 6 meter selama 20 detik.');
      }
    }

    // Abnormal heart rate / fatigue vs. the calibration baseline
    if (!(live && ppgAlert != null)) {
      _ppgArmed = true;
    } else if (_ppgArmed && now - _lastPpg > cooldownMs) {
      _ppgArmed = false;
      _lastPpg = now;
      notify('VisioGuard: kondisi jantung abnormal', ppgAlert);
    }
  }
}
