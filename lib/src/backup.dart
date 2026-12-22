// The backup itself: send every photo (and video) the PC doesn't have yet, oldest first. Used by the
// "Back up now" button, by "Choose photos", and by the automatic background backup.
//
// It's built to be stopped at any moment (the phone locks, iOS ends the background time, Wi-Fi drops):
// each photo is recorded as done the moment the PC has it, so the next run carries on from there.

import 'dart:async';
import 'dart:io';

import 'package:photo_manager/photo_manager.dart';

import 'notify.dart';
import 'pc_client.dart';
import 'store.dart';

enum Phase { idle, connecting, scanning, sending, done, offline, expired, noPermission, stopped, failed }

class BackupProgress {
  BackupProgress({
    this.phase = Phase.idle,
    this.total = 0,
    this.done = 0,
    this.sent = 0,
    this.skipped = 0,
    this.failed = 0,
    this.current = '',
    this.bytes = 0,
    this.message = '',
    this.pcName = '',
  });

  Phase phase;
  int total; // photos that needed sending this run
  int done; // ...of which handled
  int sent;
  int skipped; // already on the PC
  int failed;
  String current;
  int bytes;
  String message;
  String pcName;

  bool get running => phase == Phase.connecting || phase == Phase.scanning || phase == Phase.sending;

  BackupProgress copy() => BackupProgress(
    phase: phase,
    total: total,
    done: done,
    sent: sent,
    skipped: skipped,
    failed: failed,
    current: current,
    bytes: bytes,
    message: message,
    pcName: pcName,
  );

  Map<String, dynamic> toJson() => {
    'phase': phase.name,
    'total': total,
    'done': done,
    'sent': sent,
    'skipped': skipped,
    'failed': failed,
    'message': message,
    'pcName': pcName,
    'at': DateTime.now().millisecondsSinceEpoch,
  };
}

class CancelFlag {
  bool cancelled = false;
}

const _parallel = 3;
const _reconnectFor = Duration(seconds: 90); // how long to wait for the PC to come back mid-backup

/// A sensible file name for an asset: its original name, with an extension.
Future<String> assetFileName(AssetEntity a, File file) async {
  var name = '';
  try {
    name = await a.titleAsync;
  } catch (_) {}
  if (name.trim().isEmpty) name = file.uri.pathSegments.last;
  if (!name.contains('.')) {
    final ext = file.path.contains('.')
        ? file.path.substring(file.path.lastIndexOf('.'))
        : (a.type == AssetType.video ? '.mp4' : '.jpg');
    name = '$name$ext';
  }
  return name;
}

/// Full photo access, and on Android the photos' location too (otherwise Android strips GPS data from the originals).
const photoPermission = PermissionRequestOption(
  androidPermission: AndroidPermission(type: RequestType.common, mediaLocation: true),
);

Future<bool> hasPhotoAccess() async {
  final state = await PhotoManager.getPermissionState(requestOption: photoPermission);
  return state.hasAccess;
}

/// Every photo/video in the library that isn't on the PC yet (oldest first).
Future<List<AssetEntity>> pendingAssets(DoneSet doneSet, {required bool videos, DateTime? since}) async {
  final paths = await PhotoManager.getAssetPathList(
    onlyAll: true,
    type: videos ? RequestType.common : RequestType.image,
    filterOption: FilterOptionGroup(orders: [const OrderOption(type: OrderOptionType.createDate, asc: true)]),
  );
  if (paths.isEmpty) return [];
  final all = paths.first;
  final count = await all.assetCountAsync;
  final out = <AssetEntity>[];
  for (var start = 0; start < count; start += 500) {
    final page = await all.getAssetListRange(start: start, end: start + 500 > count ? count : start + 500);
    for (final a in page) {
      if (doneSet.contains(a.id)) continue;
      if (since != null && a.createDateTime.isBefore(since)) continue;
      out.add(a);
    }
  }
  return out;
}

/// Runs a backup until it's finished, [budget] runs out, or [cancel] is set.
/// [only]: send just these (from "Choose photos") instead of everything new.
Future<BackupProgress> runBackup({
  required Duration budget,
  List<AssetEntity>? only,
  void Function(BackupProgress)? onProgress,
  CancelFlag? cancel,
  bool background = false,
}) async {
  final store = Store.instance;
  final p = BackupProgress(phase: Phase.connecting);
  final deadline = DateTime.now().add(budget);
  void report() => onProgress?.call(p.copy());
  report();

  final pairing = await store.pairing();
  if (pairing == null) {
    p
      ..phase = Phase.failed
      ..message = 'Pair with your PC first.';
    report();
    return p;
  }
  // (In the background there's no screen, and the photo plugin's permission check needs one on Android. Without
  // permission the library simply comes back empty, so a background run just finds nothing to send.)
  if (!background && !await hasPhotoAccess()) {
    p
      ..phase = Phase.noPermission
      ..message = 'ShutterShuttle needs access to your photos.';
    report();
    return p;
  }

  await store.setBusy(true);
  final heartbeat = Timer.periodic(const Duration(seconds: 30), (_) => store.setBusy(true));
  PcClient? client;
  DoneSet? doneSet;
  try {
    Pairing located;
    try {
      located = await locatePc(pairing);
    } on PcError catch (e) {
      p
        ..phase = e.expired ? Phase.expired : Phase.offline
        ..message = e.message;
      report();
      return p;
    }
    if (located.host != pairing.host ||
        located.port != pairing.port ||
        located.pcName != pairing.pcName ||
        located.pcId != pairing.pcId) {
      await store.setPairing(located);
    }
    p.pcName = located.pcName;
    client = PcClient(located, deviceId: await store.deviceId(), deviceName: await store.deviceName());

    p.phase = Phase.scanning;
    report();
    doneSet = await DoneSet.open(located.pcId);
    final queue =
        only ?? await pendingAssets(doneSet, videos: await store.includeVideos(), since: await store.startFrom());
    p
      ..total = queue.length
      ..phase = Phase.sending;
    report();

    var next = 0;
    var lastReport = DateTime.now();
    PcError? fatal;
    final devId = await store.deviceId();
    final devName = await store.deviceName();

    // When the PC drops out mid-backup (Wi-Fi blip, PC asleep for a moment), wait for it to come back instead of
    // giving up: one shared wait, so the parallel senders don't all hammer the network.
    Future<bool>? reconnecting;
    Future<bool> waitForPc() => reconnecting ??= () async {
      final until = DateTime.now().add(_reconnectFor);
      final saved = p.current;
      try {
        while (DateTime.now().isBefore(until) && cancel?.cancelled != true && DateTime.now().isBefore(deadline)) {
          p.current = 'Lost your PC for a moment. Reconnecting…';
          report();
          try {
            final again = await locatePc(client!.pairing);
            client = PcClient(again, deviceId: devId, deviceName: devName);
            p.current = saved;
            return true;
          } on PcError catch (e) {
            if (e.expired) {
              fatal = e;
              return false;
            }
            await Future<void>.delayed(const Duration(seconds: 4));
          }
        }
        return false;
      } finally {
        reconnecting = null;
      }
    }();

    /// Sends one file, retrying a couple of times if the connection hiccups. True if it was sent, false if the PC
    /// already had it.
    Future<bool> send(File file, String name, int size, DateTime taken) async {
      for (var attempt = 1; ; attempt++) {
        try {
          if (await client!.has(name, size)) return false;
          final before = p.bytes;
          final status = await client!.upload(
            file,
            name,
            size,
            taken,
            onProgress: (sent) {
              p.bytes = before + sent;
              final now = DateTime.now();
              if (now.difference(lastReport).inMilliseconds > 200) {
                lastReport = now;
                report();
              }
            },
          );
          return status != 'duplicate';
        } on PcError catch (e) {
          if (cancel?.cancelled == true || e.expired) rethrow;
          if (!e.offline && attempt >= 3) rethrow; // the PC said no three times: a real problem with this file
          if (e.offline) {
            if (attempt >= 4 || !await waitForPc()) rethrow;
          } else {
            await Future<void>.delayed(Duration(milliseconds: 1500 * attempt));
          }
        }
      }
    }

    Future<void> worker() async {
      while (fatal == null && next < queue.length) {
        if (cancel?.cancelled == true || DateTime.now().isAfter(deadline)) return;
        final asset = queue[next++];
        File? file;
        try {
          file = await asset.loadFile(isOrigin: true);
          if (file == null) throw PcError("Couldn't read this photo (is it only in iCloud?)");
          final name = await assetFileName(asset, file);
          final size = await file.length();
          p.current = name;
          (await send(file, name, size, asset.createDateTime)) ? p.sent++ : p.skipped++;
          await doneSet!.add(asset.id);
        } on PcError catch (e) {
          if (e.offline || e.expired) {
            fatal = e;
            return;
          }
          p.failed++;
        } catch (_) {
          p.failed++;
        } finally {
          p.done++;
          if (Platform.isIOS && file != null) {
            // iOS hands us a copy of each original: tidy it up so a big backup doesn't fill the phone.
            try {
              await file.delete();
            } catch (_) {}
          }
          report();
        }
      }
    }

    await Future.wait([for (var i = 0; i < _parallel; i++) worker()]);

    if (fatal != null) {
      p
        ..phase = fatal!.expired ? Phase.expired : Phase.offline
        ..message = fatal!.message;
    } else if (p.done < p.total) {
      p.phase = Phase.stopped; // out of time or cancelled: the next run carries on
    } else {
      p.phase = Phase.done;
    }
    p.current = '';
    report();
    return p;
  } finally {
    heartbeat.cancel();
    client?.close();
    await doneSet?.close();
    await store.setBusy(false);
    if (p.total > 0 || p.phase != Phase.done || !background) {
      await store.setLastRun({...p.toJson(), 'background': background});
    }
    await notifyBackedUp(sent: p.sent, pcName: p.pcName, failed: p.failed);
  }
}
