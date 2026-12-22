import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:share_plus/share_plus.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../background.dart';
import '../backup.dart';
import '../notify.dart';
import '../pc_client.dart';
import '../store.dart';
import 'picker_screen.dart';
import 'settings_screen.dart';
import 'theme.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.onUnpaired});
  final VoidCallback onUnpaired;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  Pairing? _pairing;
  bool? _online;
  int _misses = 0;
  bool _autoDue = true; // back up once when the app opens or comes back to the front (not after every refresh)
  bool _access = true;
  bool _limited = false;
  int? _pending;
  bool _auto = false;
  Map<String, dynamic>? _lastRun;
  BackupProgress _progress = BackupProgress();
  CancelFlag? _cancel;
  List<OutItem> _outbox = [];
  final Set<String> _saving = {};
  final Set<String> _savedIds = {};
  Timer? _poll;
  bool _polling = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
    _poll = Timer.periodic(const Duration(seconds: 4), (_) => _pollOutbox());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _autoDue = true;
      _refresh();
    }
  }

  Future<void> _refresh() async {
    final store = Store.instance;
    final pairing = await store.pairing();
    final state = await PhotoManager.getPermissionState(requestOption: photoPermission);
    final auto = await store.autoBackup();
    final last = await store.lastRun();
    if (!mounted) return;
    setState(() {
      _pairing = pairing;
      _access = state.hasAccess;
      _limited = state == PermissionState.limited;
      _auto = auto;
      _lastRun = last;
    });
    if (pairing == null) return widget.onUnpaired();
    unawaited(_checkOnline());
    if (_access && !_progress.running) unawaited(_countPending());
  }

  Future<void> _checkOnline() async {
    final p = _pairing;
    if (p == null) return;
    try {
      final located = await locatePc(p);
      if (located.host != p.host || located.port != p.port || located.pcName != p.pcName) {
        await Store.instance.setPairing(located);
      }
      _misses = 0;
      if (mounted) {
        setState(() {
          _pairing = located;
          _online = true;
        });
      }
      unawaited(_pollOutbox());
      unawaited(_autoBackupOnOpen());
    } on PcError catch (e) {
      // One slow answer on phone Wi-Fi isn't a disconnect: only say the PC is gone after two misses in a row.
      _misses++;
      if (mounted && (_misses >= 2 || _online != true || e.expired)) setState(() => _online = false);
      if (e.expired && mounted) _snack(e.message);
    }
  }

  /// With automatic backup on, opening the app (or coming back to it) backs up straight away.
  Future<void> _autoBackupOnOpen() async {
    if (!_autoDue || !_auto || !_access || _progress.running || _cancel != null) return;
    _autoDue = false;
    if (await Store.instance.busy()) return; // the background backup is running right now
    if (mounted) await _backup();
  }

  Future<void> _countPending() async {
    final p = _pairing;
    if (p == null) return;
    final store = Store.instance;
    final done = await DoneSet.open(p.pcId);
    try {
      final list = await pendingAssets(done, videos: await store.includeVideos(), since: await store.startFrom());
      if (mounted) setState(() => _pending = list.length);
    } finally {
      await done.close();
    }
  }

  Future<PcClient?> _client() async {
    final p = _pairing;
    if (p == null || _online != true) return null;
    return PcClient(p, deviceId: await Store.instance.deviceId(), deviceName: await Store.instance.deviceName());
  }

  Future<void> _pollOutbox() async {
    if (_polling || _online != true || !mounted) return;
    _polling = true;
    final c = await _client();
    try {
      final items = await c?.outbox() ?? [];
      if (mounted) setState(() => _outbox = items);
    } catch (_) {
    } finally {
      c?.close();
      _polling = false;
    }
  }

  Future<void> _askAccess() async {
    final state = await PhotoManager.requestPermissionExtend(requestOption: photoPermission);
    if (!state.hasAccess) await PhotoManager.openSetting();
    await _refresh();
  }

  Future<void> _backup({List<AssetEntity>? only}) async {
    if (_progress.running) {
      _cancel?.cancelled = true;
      return;
    }
    if (!_access) return _askAccess();
    final cancel = _cancel = CancelFlag();
    unawaited(askForNotifications());
    await WakelockPlus.enable();
    try {
      final result = await runBackup(
        budget: const Duration(hours: 12),
        only: only,
        cancel: cancel,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (!mounted) return;
      if (result.phase == Phase.expired) {
        _snack(result.message);
      } else if (result.phase == Phase.done && result.total > 0) {
        HapticFeedback.mediumImpact();
      }
    } finally {
      await WakelockPlus.disable();
      _cancel = null;
      await _refresh();
    }
  }

  Future<void> _toggleAuto(bool on) async {
    if (on && !_access) await _askAccess();
    if (on) await askForNotifications();
    final scheduled = await setAutoBackup(on);
    if (mounted) setState(() => _auto = on);
    if (on && mounted && !scheduled) {
      _snack(Platform.isIOS
          ? 'On, but this iPhone has Background App Refresh off (Settings → General). Until then, opening the app backs up.'
          : "On, but the phone didn't accept the schedule. Opening the app still backs up.");
    } else if (on && mounted) {
      _snack(Platform.isIOS
          ? 'On. iPhone runs it when it can (often overnight while charging). Opening the app backs up right away.'
          : "On. It backs up about every 15 minutes while you're on Wi-Fi.");
    }
  }

  Future<void> _chooseAndSend() async {
    if (!_access) return _askAccess();
    final picked = await Navigator.of(context).push<List<AssetEntity>>(MaterialPageRoute(builder: (_) => const PickerScreen()));
    if (picked != null && picked.isNotEmpty) await _backup(only: picked);
  }

  Future<void> _sendText() async {
    final controller = TextEditingController();
    final text = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Send text or a link to your PC', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          TextField(
              controller: controller,
              autofocus: true,
              minLines: 3,
              maxLines: 8,
              decoration: const InputDecoration(border: OutlineInputBorder(), hintText: 'Type or paste here')),
          const SizedBox(height: 12),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('Send')),
        ]),
      ),
    );
    if (text == null || text.trim().isEmpty) return;
    final c = await _client();
    if (c == null) return _snack("Can't reach your PC right now.");
    try {
      await c.sendText(text);
      _snack('Sent to ${_pairing?.pcName ?? 'your PC'} ✓');
    } catch (e) {
      _snack('$e');
    } finally {
      c.close();
    }
  }

  Future<void> _save(OutItem item) async {
    if (_saving.contains(item.id)) return;
    setState(() => _saving.add(item.id));
    final c = await _client();
    try {
      if (c == null) throw PcError("Can't reach your PC right now.");
      final dir = await getTemporaryDirectory();
      final file = await c.download(item, dir);
      if (item.isImage || item.isVideo) {
        if (!(await PhotoManager.requestPermissionExtend(requestOption: photoPermission)).hasAccess) throw PcError('Allow photo access to save it.');
        final entity = item.isImage
            ? await PhotoManager.editor.saveImageWithPath(file.path, title: item.name)
            : await PhotoManager.editor.saveVideo(file, title: item.name);
        await file.delete();
        // It came from the PC: don't back it up straight back to it.
        final done = await DoneSet.open(_pairing?.pcId ?? '');
        await done.add(entity.id);
        await done.close();
      } else {
        await SharePlus.instance.share(ShareParams(files: [XFile(file.path)]));
      }
      // (Downloading it with dl=1 already tells the PC it reached the phone.)
      if (mounted) setState(() => _savedIds.add(item.id));
    } catch (e) {
      _snack('$e');
    } finally {
      c?.close();
      if (mounted) setState(() => _saving.remove(item.id));
    }
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final pc = _pairing?.pcName.isNotEmpty == true ? _pairing!.pcName : 'your PC';
    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          color: Palette.accent,
          onRefresh: _refresh,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            children: [
              Row(children: [
                const BobbingLogo(size: 48),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('ShutterShuttle',
                        style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: p.ink, letterSpacing: -0.4)),
                    const SizedBox(height: 2),
                    Row(children: [
                      _Dot(color: _online == null ? p.muted : (_online! ? p.ok : p.bad), pulse: _online == true),
                      const SizedBox(width: 7),
                      Flexible(
                        child: Text(
                          _online == null ? 'Looking for $pc…' : (_online! ? 'Connected to $pc' : '$pc is out of reach'),
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: p.muted, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ]),
                  ]),
                ),
                IconButton(
                  tooltip: 'Settings',
                  icon: Icon(Icons.settings_rounded, color: p.muted),
                  onPressed: () async {
                    final unpaired = await Navigator.of(context)
                        .push<bool>(MaterialPageRoute(builder: (_) => const SettingsScreen()));
                    if (unpaired == true) {
                      widget.onUnpaired();
                    } else {
                      await _refresh();
                    }
                  },
                ),
              ]),
              const SizedBox(height: 18),
              if (!_access) _AccessCard(onAllow: _askAccess),
              if (_access) _backupCard(context),
              const SizedBox(height: 14),
              _autoCard(context),
              const SizedBox(height: 14),
              Row(children: [
                Expanded(
                    child: OutlinedButton.icon(
                        onPressed: _progress.running ? null : _chooseAndSend,
                        icon: const Icon(Icons.photo_library_rounded),
                        label: const Text('Choose photos'))),
                const SizedBox(width: 12),
                Expanded(
                    child: OutlinedButton.icon(
                        onPressed: _sendText, icon: const Icon(Icons.chat_bubble_rounded), label: const Text('Send text'))),
              ]),
              AnimatedSize(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOut,
                child: _outbox.isEmpty ? const SizedBox(width: double.infinity) : _inbox(context),
              ),
              if (_limited)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Text(
                    'You gave ShutterShuttle access to some photos only, so only those back up. '
                    'To back up everything, allow Full Access in Settings.',
                    style: TextStyle(color: p.muted, fontSize: 13),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _backupCard(BuildContext context) {
    final p = Palette.of(context);
    final prog = _progress;
    final running = prog.running;
    String headline;
    String sub;
    double? ring;
    if (running) {
      if (prog.phase == Phase.sending && prog.total > 0) {
        headline = '${withCommas(prog.done)} of ${withCommas(prog.total)}';
        sub = prog.current.isEmpty ? 'Sending…' : 'Sending ${prog.current}';
        ring = prog.done / prog.total;
      } else {
        headline = prog.phase == Phase.connecting ? 'Connecting…' : 'Looking through your photos…';
        sub = '';
      }
    } else if (prog.phase == Phase.offline || prog.phase == Phase.expired || prog.phase == Phase.failed) {
      headline = 'Not now';
      sub = prog.message;
      ring = 0;
    } else if (_pending == null) {
      headline = 'Counting…';
      sub = '';
    } else if (_pending == 0) {
      headline = 'All backed up';
      sub = 'Every photo is safe on ${_pairing?.pcName ?? 'your PC'}.';
      ring = 1;
    } else {
      headline = '${withCommas(_pending!)} to back up';
      sub = 'Photos and videos ${_pairing?.pcName ?? 'your PC'} doesn\'t have yet.';
      ring = 0;
    }
    final last = _lastRun;
    var lastLine = '';
    if (!running && last != null) {
      final at = DateTime.fromMillisecondsSinceEpoch(last['at'] as int);
      final parts = <String>[_when(at)];
      if ((last['sent'] as int? ?? 0) > 0) parts.add('${withCommas(last['sent'] as int)} sent');
      if ((last['skipped'] as int? ?? 0) > 0) parts.add('${withCommas(last['skipped'] as int)} already there');
      if ((last['failed'] as int? ?? 0) > 0) parts.add('${withCommas(last['failed'] as int)} failed');
      if (last['background'] == true) parts.add('automatic');
      lastLine = 'Last backup: ${parts.join(' · ')}';
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
        child: Column(children: [
          SizedBox(
            width: 168,
            height: 168,
            child: Stack(alignment: Alignment.center, children: [
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: ring ?? 0),
                duration: const Duration(milliseconds: 500),
                curve: Curves.easeOutCubic,
                builder: (_, v, _) => CustomPaint(
                  size: const Size(168, 168),
                  painter: _RingPainter(value: v, spinning: ring == null, track: p.track, done: _pending == 0 && !running ? p.ok : Palette.accent),
                ),
              ),
              if (ring == null) const SizedBox(width: 168, height: 168, child: CircularProgressIndicator(strokeWidth: 12, color: Palette.accent, strokeCap: StrokeCap.round)),
              running ? const _Shuttle() : Icon(_pending == 0 ? Icons.check_rounded : Icons.photo_camera_rounded, size: 64, color: _pending == 0 ? p.ok : Palette.accentDark),
            ]),
          ),
          const SizedBox(height: 16),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            child: Text(headline,
                key: ValueKey(headline.length > 3 && running ? 'run' : headline),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: p.ink)),
          ),
          if (sub.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(sub,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(color: p.muted, height: 1.3)),
          ],
          if (running && prog.phase == Phase.sending) ...[
            const SizedBox(height: 8),
            Text(
              [
                '✓ ${withCommas(prog.sent)} sent',
                if (prog.skipped > 0) '↺ ${withCommas(prog.skipped)} already there',
                if (prog.failed > 0) '✗ ${withCommas(prog.failed)} failed',
                humanSize(prog.bytes),
              ].join('  ·  '),
              style: TextStyle(color: p.muted, fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ],
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: running ? FilledButton.styleFrom(backgroundColor: p.cream, foregroundColor: p.ink) : null,
              onPressed: _online == false && !running ? _refresh : () => _backup(),
              child: Text(running ? 'Stop' : (_online == false ? 'Try again' : 'Back up now')),
            ),
          ),
          if (lastLine.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(lastLine, textAlign: TextAlign.center, style: TextStyle(color: p.muted, fontSize: 12.5)),
          ],
          if (running) ...[
            const SizedBox(height: 8),
            Text('Keep the app open for the fastest backup.', style: TextStyle(color: p.muted, fontSize: 12.5)),
          ],
        ]),
      ),
    );
  }

  Widget _autoCard(BuildContext context) {
    final p = Palette.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 10, 12),
        child: Row(children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(color: p.cream, borderRadius: BorderRadius.circular(12)),
            child: const Icon(Icons.autorenew_rounded, color: Palette.accentDark),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Back up automatically', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: p.ink)),
              const SizedBox(height: 2),
              Text("New photos go to your PC whenever you're on its Wi-Fi.",
                  style: TextStyle(color: p.muted, fontSize: 13, height: 1.25)),
            ]),
          ),
          Switch(value: _auto, onChanged: _toggleAuto),
        ]),
      ),
    );
  }

  Widget _inbox(BuildContext context) {
    final p = Palette.of(context);
    final files = _outbox.where((i) => i.kind == 'file').toList();
    final texts = _outbox.where((i) => i.kind == 'text').toList();
    final unsaved = files.where((i) => !_savedIds.contains(i.id)).toList();
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Icon(Icons.download_rounded, color: Palette.accentDark),
              const SizedBox(width: 8),
              Expanded(
                  child: Text('From your PC', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: p.ink))),
              if (unsaved.length > 1)
                TextButton(
                    onPressed: () async {
                      for (final i in unsaved) {
                        await _save(i);
                      }
                    },
                    child: const Text('Save all')),
            ]),
            for (final t in texts)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.notes_rounded),
                title: Text(t.text, maxLines: 4, overflow: TextOverflow.ellipsis),
                trailing: IconButton(
                  icon: const Icon(Icons.copy_rounded),
                  tooltip: 'Copy',
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: t.text));
                    _snack('Copied ✓');
                  },
                ),
              ),
            for (final f in files)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(f.isImage ? Icons.image_rounded : (f.isVideo ? Icons.movie_rounded : Icons.description_rounded)),
                title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(humanSize(f.size)),
                trailing: _savedIds.contains(f.id)
                    ? Icon(Icons.check_circle_rounded, color: p.ok)
                    : _saving.contains(f.id)
                        ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3))
                        : TextButton(
                            onPressed: () => _save(f),
                            child: Text(f.isImage || f.isVideo ? (Platform.isIOS ? 'Save to Photos' : 'Save') : 'Open')),
              ),
          ]),
        ),
      ),
    );
  }

  String _when(DateTime at) {
    final now = DateTime.now();
    final hm = '${at.hour % 12 == 0 ? 12 : at.hour % 12}:${at.minute.toString().padLeft(2, '0')} ${at.hour < 12 ? 'AM' : 'PM'}';
    if (now.year == at.year && now.month == at.month && now.day == at.day) return 'today $hm';
    final y = now.subtract(const Duration(days: 1));
    if (y.year == at.year && y.month == at.month && y.day == at.day) return 'yesterday $hm';
    return '${at.month}/${at.day} $hm';
  }
}

class _AccessCard extends StatelessWidget {
  const _AccessCard({required this.onAllow});
  final VoidCallback onAllow;
  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(children: [
          const Icon(Icons.photo_library_rounded, size: 56, color: Palette.accentDark),
          const SizedBox(height: 12),
          Text('Allow photo access', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: p.ink)),
          const SizedBox(height: 6),
          Text('ShutterShuttle reads your photos only to send them to your PC. Nothing goes anywhere else.',
              textAlign: TextAlign.center, style: TextStyle(color: p.muted, height: 1.35)),
          const SizedBox(height: 16),
          SizedBox(width: double.infinity, child: FilledButton(onPressed: onAllow, child: const Text('Allow access'))),
        ]),
      ),
    );
  }
}

class _Dot extends StatefulWidget {
  const _Dot({required this.color, required this.pulse});
  final Color color;
  final bool pulse;
  @override
  State<_Dot> createState() => _DotState();
}

class _DotState extends State<_Dot> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 14,
        height: 14,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) => Stack(alignment: Alignment.center, children: [
            if (widget.pulse)
              Container(
                width: 6 + 8 * _c.value,
                height: 6 + 8 * _c.value,
                decoration: BoxDecoration(
                    shape: BoxShape.circle, color: widget.color.withValues(alpha: 0.35 * (1 - _c.value))),
              ),
            Container(width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color)),
          ]),
        ),
      );
}

/// A little photo card shuttling up into the ring while a backup runs.
class _Shuttle extends StatefulWidget {
  const _Shuttle();
  @override
  State<_Shuttle> createState() => _ShuttleState();
}

class _ShuttleState extends State<_Shuttle> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, _) {
          final t = Curves.easeInOut.transform(_c.value);
          return Opacity(
            opacity: sin(pi * _c.value).clamp(0, 1).toDouble(),
            child: Transform.translate(
              offset: Offset(0, 26 - 52 * t),
              child: Transform.rotate(
                angle: -0.2 + 0.4 * t,
                child: const Icon(Icons.photo_rounded, size: 58, color: Palette.accentDark),
              ),
            ),
          );
        },
      );
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.value, required this.spinning, required this.track, required this.done});
  final double value;
  final bool spinning;
  final Color track;
  final Color done;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect.deflate(6), 0, 2 * pi, false, stroke..color = track);
    if (!spinning && value > 0) {
      canvas.drawArc(rect.deflate(6), -pi / 2, 2 * pi * value.clamp(0, 1), false, stroke..color = done);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.spinning != spinning || old.track != track || old.done != done;
}
