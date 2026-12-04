import '../ble/glasses_link.dart' show GlassesState;
import '../logic/calibration.dart' show PostureLevel;
import '../logic/sensors_state.dart';
import 'db.dart';
import 'history_models.dart';

class SessionRepo {
  Future<int> startSession(String mode) async {
    final db = await AppDb.instance;
    return db.insert('sessions', {
      'mode': mode, // 'ble' | 'simulate'
      'started_at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> endSession(int id) async {
    final db = await AppDb.instance;
    await db.update(
      'sessions',
      {'ended_at': DateTime.now().millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// One 500 ms tick. Only the sensors the firmware is actually streaming in the
  /// current state are written (the others would just repeat stale values):
  ///
  ///   BASELINE_CREATION → imu + ppg          (IMU stays on to gate motion in every HRV window)
  ///   WORK_MODE         → imu + tof
  ///   CHECK_MODE        → imu + ppg
  ///   unknown           → nothing            (state not read yet)
  Future<void> insertTick(int sessionId, SensorsState s) async {
    final g = s.glasses;
    final wantImu = (g == GlassesState.baselineCreation ||
            g == GlassesState.workMode ||
            g == GlassesState.checkMode) &&
        s.pitchOverride != null;
    final wantPpg = g == GlassesState.baselineCreation || g == GlassesState.checkMode;
    final wantTof = g == GlassesState.workMode && s.tof.status != 'UNKNOWN';
    if (!wantImu && !wantPpg && !wantTof) return;

    final db = await AppDb.instance;
    final t = DateTime.now().millisecondsSinceEpoch;
    final b = db.batch();

    if (wantImu) {
      b.insert('imu_readings', {
        'session_id': sessionId, 't': t,
        'ax': s.imu.accel.x, 'ay': s.imu.accel.y, 'az': s.imu.accel.z,
        'gx': s.imu.gyro.x, 'gy': s.imu.gyro.y, 'gz': s.imu.gyro.z,
        'roll': s.roll, 'pitch': s.pitch, 'yaw': s.yaw, // raw, not baseline-relative
        'fhp_status': _fhp(s),
      });
    }
    if (wantPpg) {
      b.insert('ppg_readings', {
        'session_id': sessionId, 't': t,
        'ir_raw': s.ppg.irRaw, 'red_raw': s.ppg.redRaw,
        'hr_bpm': s.ppg.hrBpm, 'hr_detectable': s.ppg.hrDetectable ? 1 : 0,
        'fatigue_index': s.ppg.fatigueIndex, 'fatigue_status': s.ppg.fatigueStatus,
      });
    }
    if (wantTof) {
      b.insert('tof_readings', {
        'session_id': sessionId, 't': t,
        'distance_cm': s.tof.distanceCm, 'status': s.tof.status,
      });
    }
    await b.commit(noResult: true);
  }

  /// What the history calls "posture": the app's classification against the
  /// user's baseline when there is one, otherwise the firmware's own status.
  String _fhp(SensorsState s) {
    final raw = s.imu.fhpStatus;
    if (raw == 'SENSOR_ERROR' || !s.posture.calibrated) return raw;
    return switch (s.posture.level) {
      PostureLevel.normal => 'NORMAL',
      PostureLevel.warning => 'WARNING',
      PostureLevel.critical => 'CRITICAL',
      PostureLevel.unknown => raw,
    };
  }

  // ── History ──
  Future<List<SessionRow>> listSessions() async {
    final db = await AppDb.instance;
    final rows = await db.query('sessions', orderBy: 'id DESC');
    return rows.map(SessionRow.fromMap).toList();
  }

  Future<ReadingsHistory> queryHistory(int id) async {
    final db = await AppDb.instance;
    Future<List<DbRow>> q(String table) =>
        db.query(table, where: 'session_id = ?', whereArgs: [id], orderBy: 't');
    return ReadingsHistory(
      imu: await q('imu_readings'),
      ppg: await q('ppg_readings'),
      tof: await q('tof_readings'),
    );
  }

  Future<void> deleteSession(int id) async {
    final db = await AppDb.instance;
    await db.transaction((txn) async {
      for (final t in ['imu_readings', 'ppg_readings', 'tof_readings']) {
        await txn.delete(t, where: 'session_id = ?', whereArgs: [id]);
      }
      await txn.delete('sessions', where: 'id = ?', whereArgs: [id]);
    });
  }
}
