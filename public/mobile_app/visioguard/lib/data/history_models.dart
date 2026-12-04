typedef DbRow = Map<String, Object?>;

class SessionRow {
  final int id;
  final String mode; // 'simulate' | 'ble'
  final int startedAt; // epoch ms
  final int? endedAt; // null while running
  const SessionRow({required this.id, required this.mode, required this.startedAt, this.endedAt});

  factory SessionRow.fromMap(DbRow m) => SessionRow(
        id: (m['id'] as num).toInt(),
        mode: (m['mode'] as String?) ?? '',
        startedAt: (m['started_at'] as num).toInt(),
        endedAt: (m['ended_at'] as num?)?.toInt(),
      );

  bool get running => endedAt == null;
}

/// Readings of one session: same shape the web app's queryHistory() returns.
class ReadingsHistory {
  final List<DbRow> imu, ppg, tof;
  const ReadingsHistory({required this.imu, required this.ppg, required this.tof});
  bool get isEmpty => imu.isEmpty && ppg.isEmpty && tof.isEmpty;
}
