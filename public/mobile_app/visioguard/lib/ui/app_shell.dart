import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ble/glasses_link.dart';
import '../core/constants.dart' show checkWindowCount, hrvWindowSec;
import '../core/theme.dart';
import '../logic/flow_engine.dart' show BaselineStep;
import '../logic/history_controller.dart';
import '../logic/sensors_controller.dart';
import 'history/history_screen.dart';
import 'flow/session_summary_dialog.dart';
import 'home_screen.dart';
import 'widgets/notifications_sheet.dart';

// These flow screens will be built in Batch 4:
import 'flow/baseline_wizard.dart';
import 'flow/check_mode_screen.dart';
import 'flow/offline_banner.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});
  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  int _tab = 0;
  int _seen = 0;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sensorsProvider);

    // session ended → show the summary once
    ref.listen(sensorsProvider.select((x) => x.summary), (prev, next) {
      if (next != null) {
        showSessionSummaryDialog(context, next);
        ref.read(sensorsProvider.notifier).clearSummary();
      }
    });

    // Timer_D reached the threshold → ask "check fatigue now?"
    ref.listen(sensorsProvider.select((x) => x.flow.promptCheck), (prev, next) {
      if (next == true && prev != true) {
        final c = ref.read(sensorsProvider.notifier);
        showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: const Text('Cek kelelahan sekarang?'),
            content: Text('Anda sudah bekerja cukup lama. Pemeriksaan PRV (Pendekatan HRV) membutuhkan sekitar ${checkWindowCount * hrvWindowSec ~/ 60} menit.'),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  c.declineCheckPrompt();
                },
                child: const Text('Nanti'),
              ),
              FilledButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  c.acceptCheckPrompt();
                },
                child: const Text('Periksa'),
              ),
            ],
          ),
        );
      }
    });
    final count = s.notifications.length;
    final unread = (count - _seen).clamp(0, 99);
    final live = s.live;

    Widget body;
    bool hideTabs = false;

    // ── Screen Gating ──
    if (s.glasses == GlassesState.baselineCreation) {
      body = const BaselineWizard();
      hideTabs = true;
    } else if (s.glasses == GlassesState.checkMode) {
      body = const CheckModeScreen();
      hideTabs = true;
    } else {
      body = IndexedStack(index: _tab, children: const [HomeScreen(), HistoryScreen()]);
    }

    return PopScope(
      canPop: !live,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || !live) return;
        // System back mirrors the on-screen back buttons of the flow screens.
        final c = ref.read(sensorsProvider.notifier);
        if (s.glasses == GlassesState.checkMode) {
          c.cancelCheck();
        } else if (s.glasses == GlassesState.baselineCreation &&
            s.flow.bStep != BaselineStep.choose &&
            s.flow.bStep != BaselineStep.saving) {
          c.backToBaselineChoice();
        } else {
          FlutterForegroundTask.minimizeApp();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 16,
          title: Row(children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(color: Vg.tabActive, borderRadius: BorderRadius.circular(10)),
              child: const Icon(Icons.visibility_outlined, color: Colors.white, size: 20),
            ),
            const SizedBox(width: 10),
            const Text('VisioGuard', style: TextStyle(fontWeight: FontWeight.w800)),
          ]),
          actions: [
            Stack(alignment: Alignment.center, children: [
              IconButton(
                tooltip: 'Notifikasi',
                icon: const Icon(Icons.notifications_none_rounded),
                onPressed: () {
                  setState(() => _seen = count);
                  showNotificationsSheet(context);
                },
              ),
              if (unread > 0)
                Positioned(
                  top: 8,
                  right: 6,
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(color: Vg.red, borderRadius: BorderRadius.circular(10)),
                      child: Text('$unread',
                          style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ),
            ]),
            const SizedBox(width: 4),
          ],
          bottom: const PreferredSize(
            preferredSize: Size.fromHeight(1),
            child: Divider(height: 1, color: Vg.border),
          ),
        ),
        body: Column(
          children: [
            if (s.offline) const OfflineBanner(),
            Expanded(child: body),
          ],
        ),
        bottomNavigationBar: hideTabs
            ? null
            : NavigationBar(
                selectedIndex: _tab,
                onDestinationSelected: (i) {
                  setState(() => _tab = i);
                  if (i == 1) ref.read(historyProvider.notifier).refresh();
                },
                destinations: const [
                  NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Beranda'),
                  NavigationDestination(icon: Icon(Icons.history), label: 'Data Riwayat'),
                ],
              ),
      ),
    );
  }
}