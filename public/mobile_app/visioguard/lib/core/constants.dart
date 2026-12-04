const safeMinCm = 40.0;               // useSafeDistanceTimer.SAFE_MIN_CM
const screenReminderMin = 10;         // useNotifications.SCREEN_REMINDER_MIN
const maxNotifications = 20;

// ── Popup alerts (same values as the desktop useDesktopAlerts.js) ──
// Head deviation warning band, degrees from the calibration baseline.
const imuWarnMinDeg = 10.0;
const imuWarnMaxDeg = 20.0;

// Screen-time break reminder. The popup SAYS restReminderLabelMin minutes, but
// while debugRestReminder is true it fires every 2 minutes so it can be tested.
// ➜ Set debugRestReminder = false for a real 20-minute interval.
const debugRestReminder = false;
const restReminderLabelMin = 20;
const restReminderMs = (debugRestReminder ? 2 : restReminderLabelMin) * 60000;

// ── Hierarchical state machine (Tier 3) · HRV · fatigue check ──────────────
// ➜ debugFastHrv = true shortens every HRV window to 15 s so the baseline /
//   check flow can be tried in minutes. Set it to false for real measurements
//   (the paper specifies 60 s windows).
const debugFastHrv = false;
const hrvWindowSec = debugFastHrv ? 15 : 60;

// HRV protocol (handoff_software_v2). Windows are hrvWindowSec long, no overlap.
const baselineWindowCount = 6;     // baseline = 6 windows (~6 min)
const baselineMinValid = 5;        // accepted only if >= 5 of 6 pass the quality gates; else repeat
const checkWindowCount = 3;        // check = 3 windows (~3 min)
const checkMinValid = 2;           // valid only if >= 2 of 3 pass; else "tidak valid, tempel ulang"

const postureCaptureSec = 5;       // upright-posture capture time (BASELINE step 2)
const postureMaxStdDeg = 3.0;      // reject the capture if the head moved more than this

// Timer_D: continuous work time before the app asks "Check fatigue now?"
const debugFastWorkTimer = false;  // true → ask after 2 minutes (testing)
const workCheckThresholdSec = (debugFastWorkTimer ? 2 : 20) * 60;
const checkSnoozeMin = 5;          // "Nanti" → ask again after this many minutes

// Decision rule: median RMSSD / SDNN of the valid check windows vs. the baseline medians.
//   RMSSD down >= fatigueDropRmssd AND SDNN down → "HRV turun dibanding baseline"
//   RMSSD down only                              → softer message
// 20 % is a conservative starting value, NOT yet validated (Params.drop_thr). HR and pNN50
// are not used in the decision.
const fatigueDropRmssd = 0.20;

// PPG stream (firmware ppgReadBatch: ~10 consecutive IR samples every 100 ms)
// Nominal rate only: the real rate is measured per window (observed ~98.6–98.8 Hz on the
// MAX30102's internal oscillator) and used for the time axis.
const ppgSampleRateHz = 100;
const ppgBatchMax = 24;           // firmware PPG_BATCH_MAX — a packet this full means samples were probably lost
const ppgRateTolerance = 0.15;    // measured sample rate must be within ±15 % of 100 Hz

// Offline mode: how long to keep retrying after an UNEXPECTED BLE drop.
const reconnectWindowSec = 30;

/// 920 → "15 menit 20 detik", 45 → "45 detik"
String formatDuration(int totalSeconds) {
  final m = totalSeconds ~/ 60;
  final s = totalSeconds % 60;
  return m == 0 ? '$s detik' : '$m menit $s detik';
}

const _months = [
  'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni',
  'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember',
];

/// "18:14, 6 Juni"
String fmtStamp(DateTime d) {
  final hh = d.hour.toString().padLeft(2, '0');
  final mm = d.minute.toString().padLeft(2, '0');
  return '$hh:$mm, ${d.day} ${_months[d.month - 1]}';
}
