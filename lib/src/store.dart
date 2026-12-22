// Settings and backup progress, kept on the phone only. Nothing here ever leaves the phone except to your own PC.
//
// SharedPreferencesAsync has no in-memory cache, so the app and the background backup always see the same values.

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'pc_client.dart';

class Store {
  Store._();
  static final Store instance = Store._();
  final SharedPreferencesAsync _p = SharedPreferencesAsync();

  Future<Pairing?> pairing() async {
    final s = await _p.getString('pairing');
    if (s == null) return null;
    try {
      return Pairing.fromJson(jsonDecode(s) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> setPairing(Pairing? p) async =>
      p == null ? _p.remove('pairing') : _p.setString('pairing', jsonEncode(p.toJson()));

  /// A random id for this phone, so the PC can tell its phones apart. Not tied to the device or to you.
  Future<String> deviceId() async {
    var id = await _p.getString('deviceId');
    if (id == null) {
      final r = Random.secure();
      id = List.generate(10, (_) => r.nextInt(36).toRadixString(36)).join();
      await _p.setString('deviceId', id);
    }
    return id;
  }

  Future<String> deviceName() async =>
      await _p.getString('deviceName') ?? (Platform.isIOS ? 'iPhone' : 'Android phone');
  Future<void> setDeviceName(String v) => _p.setString('deviceName', v.trim().isEmpty ? 'Phone' : v.trim());

  Future<bool> autoBackup() async => await _p.getBool('autoBackup') ?? false;
  Future<void> setAutoBackup(bool v) => _p.setBool('autoBackup', v);

  /// Has the setup walkthrough been shown (it opens by itself on first launch)?
  Future<bool> seenWalkthrough() async => await _p.getBool('seenWalkthrough') ?? false;
  Future<void> setSeenWalkthrough() => _p.setBool('seenWalkthrough', true);

  Future<bool> includeVideos() async => await _p.getBool('includeVideos') ?? true;
  Future<void> setIncludeVideos(bool v) => _p.setBool('includeVideos', v);

  /// Back up only photos taken after this moment (null = the whole library).
  Future<DateTime?> startFrom() async {
    final ms = await _p.getInt('startFrom');
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<void> setStartFrom(DateTime? d) =>
      d == null ? _p.remove('startFrom') : _p.setInt('startFrom', d.millisecondsSinceEpoch);

  /// A backup in the app holds this for a minute at a time, so a background run doesn't start alongside it.
  Future<bool> busy() async => (await _p.getInt('busyUntil') ?? 0) > DateTime.now().millisecondsSinceEpoch;
  Future<void> setBusy(bool on) => on
      ? _p.setInt('busyUntil', DateTime.now().add(const Duration(seconds: 75)).millisecondsSinceEpoch)
      : _p.remove('busyUntil');

  Future<Map<String, dynamic>?> lastRun() async {
    final s = await _p.getString('lastRun');
    return s == null ? null : jsonDecode(s) as Map<String, dynamic>;
  }

  Future<void> setLastRun(Map<String, dynamic> v) => _p.setString('lastRun', jsonEncode(v));
}

/// Which photos are already safely on a PC: one asset id per line, a file per PC.
class DoneSet {
  DoneSet._(this._file, this.ids);
  final File _file;
  final Set<String> ids;

  static Future<DoneSet> open(String pcId) async {
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}/backed_up_${pcId.isEmpty ? 'pc' : pcId}.txt');
    final ids = <String>{};
    if (await file.exists()) {
      for (final line in await file.readAsLines()) {
        if (line.isNotEmpty) ids.add(line);
      }
    }
    return DoneSet._(file, ids);
  }

  bool contains(String id) => ids.contains(id);

  // One open file, and writes queued one after another: two uploads finishing at the same moment must not
  // overwrite each other's line (FileMode.append seeks to the end, it isn't an atomic append).
  RandomAccessFile? _raf;
  Future<void> _queue = Future.value();

  Future<void> add(String id) {
    if (!ids.add(id)) return _queue;
    return _queue = _queue.then((_) async {
      _raf ??= await _file.open(mode: FileMode.append);
      await _raf!.writeString('$id\n');
      await _raf!.flush();
    });
  }

  Future<void> close() async {
    await _queue;
    await _raf?.close();
    _raf = null;
  }

  Future<void> clear() async {
    await _queue;
    await _raf?.close();
    _raf = null;
    ids.clear();
    if (await _file.exists()) await _file.delete();
  }
}
