// End-to-end: the PC drops out in the middle of a backup and comes back. The backup should wait for it, carry on,
// finish with nothing failed, and post the "photos backed up" notification.
//
// Driven by a script that watches for "E2E MIDWAY", stops the desktop server for ~20 s, then starts it again.
//
//   flutter build apk --debug -t integration_test/reconnect_test.dart --dart-define=PAIR_LINK=http://127.0.0.1:8931/?k=e2ekey

import 'dart:convert';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shuttershuttle/src/backup.dart';
import 'package:shuttershuttle/src/pc_client.dart';
import 'package:shuttershuttle/src/store.dart';

const link = String.fromEnvironment('PAIR_LINK');

// ignore: avoid_print
void log(String what, Object value) => print('E2E $what ${value is String ? value : jsonEncode(value)}');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a backup survives the PC dropping out', (tester) async {
    final p = Pairing.fromLink(link)!;
    final hello = await sayHello(p.host, p.port, p.key);
    expect(hello, isNotNull, reason: 'hello failed: $lastHelloError');
    await Store.instance.setPairing(p.copyWith(pcId: hello!.id, pcName: hello.name));
    await Store.instance.setDeviceName('Reconnect Phone');
    final done = await DoneSet.open(hello.id);
    await done.clear();
    expect(await hasPhotoAccess(), isTrue, reason: 'grant the photo permission with adb first');

    var announced = false;
    final sw = Stopwatch()..start();
    final result = await runBackup(
      budget: const Duration(minutes: 8),
      onProgress: (pr) {
        if (!announced && pr.done >= 3) {
          announced = true;
          log('MIDWAY', {'done': pr.done, 'total': pr.total});
        }
        if (pr.current.startsWith('Lost your PC')) log('RECONNECTING', pr.done);
      },
    );
    log('result', {...result.toJson(), 'seconds': sw.elapsed.inSeconds});
    expect(result.phase, Phase.done, reason: result.message);
    expect(result.failed, 0);
    expect(result.done, result.total);

    final active = await FlutterLocalNotificationsPlugin()
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.getActiveNotifications();
    log('notifications', [for (final n in active ?? <ActiveNotification>[]) '${n.title} / ${n.body}']);
    expect(active?.any((n) => (n.title ?? '').contains('backed up')), isTrue);
    log('RESULT', 'ALL PASSED');
  });
}
