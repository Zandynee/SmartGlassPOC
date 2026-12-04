import 'hrv_engine.dart';

/// Shown after "Akhiri sesi".
class SessionSummary {
  final int? sessionId;
  final DateTime start, end;
  final int workSeconds; // Timer_D at the end
  final double? avgDistanceCm;
  final double? goodPosturePct;
  final List<FatigueResult> checks;
  const SessionSummary({
    required this.sessionId,
    required this.start,
    required this.end,
    required this.workSeconds,
    required this.avgDistanceCm,
    required this.goodPosturePct,
    required this.checks,
  });

  Duration get duration => end.difference(start);
  int get fatigueCount => checks.where((c) => c.fatigued).length;
}
