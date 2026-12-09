import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'capture/capture_app.dart';
import 'data/api_config.dart';
import 'data/app_database.dart';
import 'data/repositories.dart';
import 'data/study_repository.dart';
import 'overlay/overlay_app.dart';
import 'services/auth_service.dart';
import 'services/cloud_sync_service.dart';
import 'services/reminder_service.dart';
import 'services/runtime_sync.dart';
import 'services/summary_worker.dart';
import 'state/app_state.dart';
import 'state/study_state.dart';
import 'ui/home_shell.dart';
import 'ui/screens/login_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = await AppDatabase.instance();

  String? token;
  var guest = false;
  const cloudEnabled = ApiConfig.cloudEnabled;
  if (cloudEnabled) {
    try {
      token = await AuthService().getToken();
      guest = await AuthService().isGuest();
    } catch (e) {
      // Secure storage can fail after a restore from backup; treat as signed out.
      debugPrint('Could not read saved session: $e');
    }
  }
  final showHome = !cloudEnabled || token != null || guest;

  final progress = ProgressRepository(db);
  final reminders = ReminderService(progress);
  // The marketplace stays on the device; the cloud only carries the user's own data.
  final market = MarketplaceState(MarketplaceRepository(db));
  final myWidgets = MyWidgetsState(WidgetRepository(db), RuntimeSync(reminders));
  final notebookRepo = NotebookRepository(db);
  final notebooks = NotebooksState(notebookRepo);
  final study = StudyState(StudyRepository(db), notebookRepo, SummaryWorker(notebookRepo));

  // Loaded in the background; screens show a spinner until ready.
  market.load();
  myWidgets.load();
  notebooks.load();

  if (cloudEnabled) {
    final sync = CloudSyncService();
    sync.onLocalDataChanged = () async {
      await myWidgets.load();
      await notebooks.load();
    };
    // Push shortly after anything the user changes.
    notebooks.addListener(sync.schedulePush);
    myWidgets.addListener(sync.schedulePush);
    if (token != null) unawaited(sync.start());
  }

  runApp(
    MultiProvider(
      providers: [
        Provider.value(value: progress),
        Provider.value(value: reminders),
        ChangeNotifierProvider.value(value: market),
        ChangeNotifierProvider.value(value: myWidgets),
        ChangeNotifierProvider.value(value: notebooks),
        ChangeNotifierProvider.value(value: study),
      ],
      child: WidgetMarketApp(showHome: showHome),
    ),
  );
}

/// Entry point for the floating overlay (started by flutter_overlay_window).
@pragma('vm:entry-point')
void overlayMain() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const OverlayApp());
}

/// Entry point for CaptureActivity ("Send to Notebook" from other apps).
@pragma('vm:entry-point')
void captureMain() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const CaptureApp());
}

class WidgetMarketApp extends StatelessWidget {
  const WidgetMarketApp({super.key, required this.showHome});

  /// False when the user must log in (or choose to continue without an account).
  final bool showHome;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Widget Market',
      debugShowCheckedModeBanner: false,
      theme: appTheme(Brightness.light),
      darkTheme: appTheme(Brightness.dark),
      home: showHome ? const HomeShell() : const LoginScreen(),
    );
  }
}
