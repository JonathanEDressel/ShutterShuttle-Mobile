// End-to-end: the real app code on a real phone/emulator, against the real desktop server (tool/test_server.py).
//
//   flutter test integration_test/app_test.dart -d <device> \
//     --dart-define=PAIR_LINK=http://10.0.2.2:8931/?k=e2ekey --dart-define=EXPECT_PHOTOS=12
//
// The photo library permission is granted from outside (adb / simctl) while the test waits for it.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shuttershuttle/main.dart';
import 'package:shuttershuttle/src/background.dart';
import 'package:shuttershuttle/src/backup.dart';
import 'package:shuttershuttle/src/pc_client.dart';
import 'package:shuttershuttle/src/store.dart';
import 'package:workmanager/workmanager.dart';

const link = String.fromEnvironment('PAIR_LINK');
const expectPhotos = int.fromEnvironment('EXPECT_PHOTOS');

// ignore: avoid_print
void log(String what, Object value) => print('E2E $what ${value is String ? value : jsonEncode(value)}');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('pair, back up, receive from the PC, send text, home screen', (tester) async {
    final p = Pairing.fromLink(link);
    expect(p, isNotNull, reason: 'PAIR_LINK must be a ShutterShuttle link');

    // Only the real PC (which knows the key) passes the hello check.
    expect(await sayHello(p!.host, p.port, 'not-the-key'), isNull);
    final hello = await sayHello(p.host, p.port, p.key);
    expect(hello, isNotNull, reason: 'hello failed: $lastHelloError');
    log('hello', {'id': hello!.id, 'name': hello.name, 'version': hello.version});
    await Store.instance.setPairing(p.copyWith(pcId: hello.id, pcName: hello.name));
    await Store.instance.setDeviceName('E2E Phone');
    await (await DoneSet.open(hello.id)).clear();

    // Wait for the photo permission to be granted from outside.
    for (var i = 0; i < 90 && !await hasPhotoAccess(); i++) {
      if (Platform.isIOS && i % 10 == 0) {
        // On iOS, once simctl has granted it, asking returns at once without a dialog.
        try {
          await PhotoManager.requestPermissionExtend(requestOption: photoPermission).timeout(const Duration(seconds: 5));
        } catch (_) {}
      }
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    expect(await hasPhotoAccess(), isTrue, reason: 'grant the photo permission with adb/simctl');

    final first = await runBackup(budget: const Duration(minutes: 5));
    log('first', first.toJson());
    expect(first.phase, Phase.done, reason: first.message);
    expect(first.failed, 0);
    expect(first.sent + first.skipped, first.total);
    if (expectPhotos > 0) expect(first.total, expectPhotos);
    expect(first.sent, greaterThan(0));

    final second = await runBackup(budget: const Duration(minutes: 1));
    log('second', second.toJson());
    expect(second.phase, Phase.done);
    expect(second.total, 0, reason: 'nothing new since the first run');

    await (await DoneSet.open(hello.id)).clear(); // "Check everything again"
    final third = await runBackup(budget: const Duration(minutes: 3));
    log('third', third.toJson());
    expect(third.sent, 0, reason: 'the PC already has every one');
    expect(third.skipped, first.total);

    // From the PC: the text and the picture it shares.
    final client = PcClient(p.copyWith(pcId: hello.id), deviceId: await Store.instance.deviceId(), deviceName: 'E2E Phone');
    final items = await client.outbox();
    log('outbox', [for (final i in items) '${i.kind}:${i.name}']);
    expect(items.any((i) => i.kind == 'text' && i.text == 'hello from the PC'), isTrue);
    final pic = items.firstWhere((i) => i.kind == 'file');
    final file = await client.download(pic, Directory.systemTemp);
    expect(await file.length(), pic.size);
    final saved = await PhotoManager.editor.saveImageWithPath(file.path, title: pic.name);
    log('saved to gallery', saved.id);
    await (await DoneSet.open(hello.id)).add(saved.id); // as the app does: not backed up straight back
    await client.sendText('hello from the phone');
    client.close();

    // A PC that isn't there: a clear "offline" error, not a hang.
    final sw = Stopwatch()..start();
    await expectLater(locatePc(Pairing(host: '127.0.0.1', port: 9, key: 'x', pcId: 'nobody')),
        throwsA(isA<PcError>().having((e) => e.offline, 'offline', isTrue)));
    log('offline detected in ms', sw.elapsedMilliseconds);

    // Automatic backup gets scheduled.
    await initBackground();
    final scheduled = await setAutoBackup(true);
    if (Platform.isAndroid) {
      expect(scheduled, isTrue);
      expect(await Workmanager().isScheduledByUniqueName(androidTask), isTrue);
    }
    log('auto backup scheduled', scheduled);

    // The home screen shows up and finds the PC.
    await tester.pumpWidget(const ShutterShuttleApp(paired: true));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(find.text('Back up automatically'), findsOneWidget);
    expect(find.textContaining('Connected to'), findsOneWidget);
    expect(find.text('All backed up'), findsOneWidget);
    expect(find.text('From your PC'), findsOneWidget);
    log('home screen', 'ok');
    log('RESULT', 'ALL PASSED');
  });
}
