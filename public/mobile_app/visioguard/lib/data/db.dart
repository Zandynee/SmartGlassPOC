import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Same tables/columns as the desktop app's db/schema.sql, plus `baselines`
/// (v3, nullable halves since v4): the user's baseline from BASELINE_CREATION, one row (id = 1).
class AppDb {
  static Database? _db;

  static Future<Database> get instance async => _db ??= await _open();

  static Future<Database> _open() async {
    final path = p.join(await getDatabasesPath(), 'visioguard.db');
    return openDatabase(
      path,
      version: 4,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, _) => _createAll(db),
      onUpgrade: (db, oldV, newV) async {
        if (oldV < 2) {
          // v1 (early scaffold) used tables imu/ppg/tof. Dev data only: drop it.
          for (final t in ['imu', 'ppg', 'tof']) {
            await db.execute('DROP TABLE IF EXISTS $t');
          }
          await db.execute('DELETE FROM sessions');
          await _createAll(db);
        }
        if (oldV < 3) {
          // v2 → v3 only adds a table: recorded sessions are kept.
          await _createBaselines(db);
        }
        if (oldV == 3) {
          // v3 → v4: theta_ref / HRV columns become nullable (IMU and PPG baselines
          // can be saved separately). Existing baseline row is kept.
          await db.execute('ALTER TABLE baselines RENAME TO baselines_old');
          await _createBaselines(db);
          await db.execute('''
            INSERT INTO baselines (id, created_at, theta_ref, sdnn, rmssd, pnn50, mean_hr, windows)
            SELECT id, created_at, theta_ref, sdnn, rmssd, pnn50, mean_hr, windows FROM baselines_old''');
          await db.execute('DROP TABLE baselines_old');
        }
      },
    );
  }

  static Future<void> _createAll(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sessions (
        id          INTEGER PRIMARY KEY AUTOINCREMENT,
        started_at  INTEGER NOT NULL,
        ended_at    INTEGER,
        mode        TEXT NOT NULL
      )''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS imu_readings (
        id          INTEGER PRIMARY KEY AUTOINCREMENT,
        session_id  INTEGER NOT NULL,
        t           INTEGER NOT NULL,
        ax REAL, ay REAL, az REAL,
        gx REAL, gy REAL, gz REAL,
        roll REAL, pitch REAL, yaw REAL,
        fhp_status  TEXT,
        FOREIGN KEY (session_id) REFERENCES sessions(id)
      )''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ppg_readings (
        id             INTEGER PRIMARY KEY AUTOINCREMENT,
        session_id     INTEGER NOT NULL,
        t              INTEGER NOT NULL,
        ir_raw         INTEGER,
        red_raw        INTEGER,
        hr_bpm         REAL,
        hr_detectable  INTEGER,
        fatigue_index  REAL,
        fatigue_status TEXT,
        FOREIGN KEY (session_id) REFERENCES sessions(id)
      )''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS tof_readings (
        id          INTEGER PRIMARY KEY AUTOINCREMENT,
        session_id  INTEGER NOT NULL,
        t           INTEGER NOT NULL,
        distance_cm REAL,
        status      TEXT,
        FOREIGN KEY (session_id) REFERENCES sessions(id)
      )''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_imu_s ON imu_readings(session_id, t)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_ppg_s ON ppg_readings(session_id, t)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_tof_s ON tof_readings(session_id, t)');
    await _createBaselines(db);
  }

  static Future<void> _createBaselines(Database db) => db.execute('''
      CREATE TABLE IF NOT EXISTS baselines (
        id          INTEGER PRIMARY KEY,
        created_at  INTEGER NOT NULL,
        theta_ref   REAL,
        sdnn        REAL,
        rmssd       REAL,
        pnn50       REAL,
        mean_hr     REAL,
        windows     INTEGER
      )''');
}
