// Automatic backup while the app is closed.
//
// Android: WorkManager runs it about every 15 minutes while the phone is on Wi-Fi with a healthy battery, for up to
// ~9 minutes each time. iOS decides on its own when background apps may run: a short refresh now and then, and longer
// "processing" time usually overnight while charging. Either way, each run carries on where the last one stopped.

import 'dart:io';

import 'package:photo_manager/photo_manager.dart';
import 'package:workmanager/workmanager.dart';

import 'backup.dart';
import 'store.dart';

const androidTask = 'shuttershuttle-auto-backup';
const iosRefreshTask = 'io.github.jonathanedressel.shuttershuttle.refresh';
const iosProcessingTask = 'io.github.jonathanedressel.shuttershuttle.backup';

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      if (!await Store.instance.autoBackup()) return true;
      if (await Store.instance.busy()) return true; // the app is backing up right now
      await PhotoManager.setIgnorePermissionCheck(true); // can't ask for permission from the background
      final budget = switch (task) {
        iosRefreshTask => const Duration(seconds: 22),
        iosProcessingTask => const Duration(minutes: 20),
        _ => const Duration(minutes: 9),
      };
      await runBackup(budget: budget, background: true);
      if (Platform.isIOS && task == iosProcessingTask) await _scheduleIosProcessing();
    } catch (_) {
      // Never fail the task: a failed task gets backed off by the OS. The next run tries again.
    }
    return true;
  });
}

Future<void> initBackground() async {
  await Workmanager().initialize(callbackDispatcher);
}

Future<void> _scheduleIosProcessing() => Workmanager().registerProcessingTask(
      iosProcessingTask,
      iosProcessingTask,
      initialDelay: const Duration(minutes: 30),
      constraints: Constraints(networkType: NetworkType.connected),
    );

/// Turns automatic backup on or off (and remembers it). Returns false if the phone wouldn't take the schedule
/// (Background App Refresh switched off, or a simulator without background tasks): the setting is still saved, and
/// opening the app keeps backing up.
Future<bool> setAutoBackup(bool on) async {
  await Store.instance.setAutoBackup(on);
  try {
    await _applySchedule(on);
    return true;
  } catch (_) {
    return false;
  }
}

Future<void> _applySchedule(bool on) async {
  if (!on) {
    if (Platform.isAndroid) {
      await Workmanager().cancelByUniqueName(androidTask);
    } else {
      await Workmanager().cancelAll();
    }
    return;
  }
  if (Platform.isAndroid) {
    await Workmanager().registerPeriodicTask(
      androidTask,
      androidTask,
      frequency: const Duration(minutes: 15),
      constraints: Constraints(networkType: NetworkType.unmetered, requiresBatteryNotLow: true),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );
  } else if (Platform.isIOS) {
    await Workmanager().registerPeriodicTask(iosRefreshTask, iosRefreshTask,
        frequency: const Duration(minutes: 20), constraints: Constraints(networkType: NetworkType.connected));
    await _scheduleIosProcessing();
  }
}

/// Re-submit the iOS requests each time the app opens (iOS forgets them after they run).
Future<void> refreshSchedule() async {
  if (await Store.instance.autoBackup()) await setAutoBackup(true);
}
