import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;
import '../logic/calibration.dart';
import '../logic/hrv_engine.dart';
import 'db.dart';

/// The user's baseline, saved on the phone (one row).
class BaselineRepo {
  Future<UserBaseline?> load() async {
    final db = await AppDb.instance;
    final rows = await db.query('baselines', where: 'id = 1');
    if (rows.isEmpty) return null;
    final r = rows.first;
    // Each half is optional: a NULL rmssd means no PPG baseline was saved.
    final hasHrv = r['rmssd'] != null && r['sdnn'] != null;
    return UserBaseline(
      thetaRef: (r['theta_ref'] as num?)?.toDouble(),
      at: DateTime.fromMillisecondsSinceEpoch((r['created_at'] as num).toInt()),
      hrv: hasHrv
          ? HrvBaseline(
              sdnn: (r['sdnn'] as num).toDouble(),
              rmssd: (r['rmssd'] as num).toDouble(),
              pnn50: ((r['pnn50'] as num?) ?? 0).toDouble(),
              meanHr: ((r['mean_hr'] as num?) ?? 0).toDouble(),
              windows: ((r['windows'] as num?) ?? 0).toInt(),
            )
          : null,
    );
  }

  Future<void> save(UserBaseline b) async {
    final db = await AppDb.instance;
    await db.insert(
      'baselines',
      {
        'id': 1,
        'created_at': b.at.millisecondsSinceEpoch,
        'theta_ref': b.thetaRef,
        'sdnn': b.hrv?.sdnn,
        'rmssd': b.hrv?.rmssd,
        'pnn50': b.hrv?.pnn50,
        'mean_hr': b.hrv?.meanHr,
        'windows': b.hrv?.windows,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> clear() async {
    final db = await AppDb.instance;
    await db.delete('baselines');
  }
}
