// Port of useHistoryData + the UI state of HistoryPage.
// Readings are cached per session id, so switching Hari/Minggu/Bulan or paging
// does not hit the database again. refresh() clears the cache (needed for
// sessions that are still recording).

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/history_models.dart';
import '../data/session_repo.dart';
import 'history_utils.dart';
import 'providers.dart';

const _u = Object();
const _chunk = 4; // sessions fetched in parallel

class HistoryState {
  final Timeframe timeframe;
  final int anchor;
  final int customFrom, customTo;
  final String mode; // 'all' | session mode
  final List<String> activeIds;
  final List<SessionRow> allSessions;
  final Map<int, ReadingsHistory> histories;
  final bool loadingList, loadingReadings;
  final String? error;

  const HistoryState({
    required this.timeframe,
    required this.anchor,
    required this.customFrom,
    required this.customTo,
    required this.mode,
    required this.activeIds,
    required this.allSessions,
    required this.histories,
    required this.loadingList,
    required this.loadingReadings,
    required this.error,
  });

  factory HistoryState.initial() {
    final today = startOfTodayMs();
    return HistoryState(
      timeframe: Timeframe.week,
      anchor: DateTime.now().millisecondsSinceEpoch,
      customFrom: today - 6 * kDay,
      customTo: today,
      mode: 'all',
      activeIds: const ['hr'],
      allSessions: const [],
      histories: const {},
      loadingList: true,
      loadingReadings: false,
      error: null,
    );
  }

  bool get loading => loadingList || loadingReadings;

  HistoryState copyWith({
    Timeframe? timeframe,
    int? anchor,
    int? customFrom,
    int? customTo,
    String? mode,
    List<String>? activeIds,
    List<SessionRow>? allSessions,
    Map<int, ReadingsHistory>? histories,
    bool? loadingList,
    bool? loadingReadings,
    Object? error = _u,
  }) =>
      HistoryState(
        timeframe: timeframe ?? this.timeframe,
        anchor: anchor ?? this.anchor,
        customFrom: customFrom ?? this.customFrom,
        customTo: customTo ?? this.customTo,
        mode: mode ?? this.mode,
        activeIds: activeIds ?? this.activeIds,
        allSessions: allSessions ?? this.allSessions,
        histories: histories ?? this.histories,
        loadingList: loadingList ?? this.loadingList,
        loadingReadings: loadingReadings ?? this.loadingReadings,
        error: identical(error, _u) ? this.error : error as String?,
      );
}

class HistoryController extends Notifier<HistoryState> {
  late SessionRepo _repo;
  final _cache = <int, ReadingsHistory>{};
  int _gen = 0;
  bool _disposed = false;

  @override
  HistoryState build() {
    _repo = ref.read(sessionRepoProvider);
    ref.onDispose(() => _disposed = true);
    Future.microtask(_loadList);
    return HistoryState.initial();
  }

  TimeRange get _range =>
      getRange(state.timeframe, state.anchor, state.customFrom, state.customTo);

  // ── loading ──
  Future<void> _loadList() async {
    state = state.copyWith(loadingList: true);
    try {
      final rows = await _repo.listSessions();
      if (_disposed) return;
      state = state.copyWith(allSessions: rows, error: null, loadingList: false);
    } catch (e) {
      if (_disposed) return;
      state = state.copyWith(error: e.toString(), loadingList: false);
      return;
    }
    await _loadReadings();
  }

  Future<(int, ReadingsHistory?)> _fetch(SessionRow s) async {
    try {
      return (s.id, await _repo.queryHistory(s.id));
    } catch (e) {
      debugPrint('queryHistory failed for session ${s.id}: $e'); // retried on refresh
      return (s.id, null);
    }
  }

  Future<void> _loadReadings() async {
    final gen = ++_gen;
    final range = _range;
    final now = DateTime.now().millisecondsSinceEpoch;
    final need = state.allSessions
        .where((s) => overlapsRange(s, range, now) && !_cache.containsKey(s.id))
        .toList();

    if (need.isEmpty) {
      state = state.copyWith(histories: Map.of(_cache), loadingReadings: false);
      return;
    }

    state = state.copyWith(loadingReadings: true);
    for (var i = 0; i < need.length; i += _chunk) {
      final res = await Future.wait(need.skip(i).take(_chunk).map(_fetch));
      if (_disposed || gen != _gen) return; // a newer load took over
      for (final (id, h) in res) {
        if (h != null) _cache[id] = h;
      }
      state = state.copyWith(histories: Map.of(_cache));
    }
    if (!_disposed && gen == _gen) state = state.copyWith(loadingReadings: false);
  }

  /// Make sure one session's readings are loaded (used by the detail page).
  Future<void> ensureLoaded(int id) async {
    if (_cache.containsKey(id)) return;
    try {
      _cache[id] = await _repo.queryHistory(id);
      if (!_disposed) state = state.copyWith(histories: Map.of(_cache));
    } catch (e) {
      debugPrint('ensureLoaded failed: $e');
    }
  }

  // ── public actions ──
  Future<void> refresh() async {
    _cache.clear();
    state = state.copyWith(histories: const {});
    await _loadList();
  }

  void setTimeframe(Timeframe tf) {
    state = state.copyWith(timeframe: tf);
    _loadReadings();
  }

  void shift(int dir) {
    if (state.timeframe == Timeframe.custom) {
      final (f, t) = shiftCustom(state.customFrom, state.customTo, dir);
      state = state.copyWith(customFrom: f, customTo: t);
    } else {
      state = state.copyWith(anchor: shiftAnchor(state.timeframe, state.anchor, dir));
    }
    _loadReadings();
  }

  void goNow() {
    final today = startOfTodayMs();
    state = state.copyWith(
      anchor: DateTime.now().millisecondsSinceEpoch,
      customFrom: state.timeframe == Timeframe.custom ? today - 6 * kDay : null,
      customTo: state.timeframe == Timeframe.custom ? today : null,
    );
    _loadReadings();
  }

  void setCustom(int from, int to) {
    state = state.copyWith(customFrom: from, customTo: to);
    _loadReadings();
  }

  void setMode(String mode) => state = state.copyWith(mode: mode);

  void toggleMetric(String id) {
    final cur = state.activeIds;
    if (cur.contains(id)) {
      if (cur.length > 1) state = state.copyWith(activeIds: cur.where((x) => x != id).toList());
    } else {
      state = state.copyWith(activeIds: [...cur, id]);
    }
  }

  Future<void> deleteSession(int id) async {
    await _repo.deleteSession(id);
    _cache.remove(id);
    state = state.copyWith(
      allSessions: state.allSessions.where((s) => s.id != id).toList(),
      histories: Map.of(_cache),
    );
  }
}

final historyProvider =
    NotifierProvider<HistoryController, HistoryState>(HistoryController.new);

// ── derived data (what HistoryPage computed with useMemo) ──
class ModeOption {
  final String value, label;
  const ModeOption(this.value, this.label);
}

class HistoryView {
  final TimeRange range;
  final List<SessionRow> sessions;
  final BucketUnit unit;
  final List<AggPoint> points;
  final Map<String, MetricSummary> summary;
  final List<MetricDef> activeMetrics;
  final List<ModeOption> modeOptions;
  final bool canNext;
  const HistoryView({
    required this.range,
    required this.sessions,
    required this.unit,
    required this.points,
    required this.summary,
    required this.activeMetrics,
    required this.modeOptions,
    required this.canNext,
  });
}

final historyViewProvider = Provider<HistoryView>((ref) {
  final s = ref.watch(historyProvider);
  final now = DateTime.now().millisecondsSinceEpoch;
  final range = getRange(s.timeframe, s.anchor, s.customFrom, s.customTo);

  final modes = <String>{for (final x in s.allSessions) if (x.mode.isNotEmpty) x.mode}.toList();
  final modeOptions = [
    const ModeOption('all', 'Semua sesi'),
    for (final m in modes) ModeOption(m, modeLabel(m)),
  ];

  final sessions = s.allSessions
      .where((x) => overlapsRange(x, range, now) && (s.mode == 'all' || x.mode == s.mode))
      .toList()
    ..sort((a, b) => b.startedAt.compareTo(a.startedAt));

  final b = makeBuckets(range.start, range.end);
  final agg = aggregate(b.buckets, [for (final x in sessions) s.histories[x.id]], range);

  return HistoryView(
    range: range,
    sessions: sessions,
    unit: b.unit,
    points: agg.points,
    summary: agg.summary,
    activeMetrics: kMetrics.where((m) => s.activeIds.contains(m.id)).toList(),
    modeOptions: modeOptions,
    canNext: range.end <= now,
  );
});
