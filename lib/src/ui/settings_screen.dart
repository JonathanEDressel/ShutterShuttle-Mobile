import 'package:material_ui/material_ui.dart';

import '../background.dart';
import '../pc_client.dart';
import '../store.dart';
import 'theme.dart';
import 'walkthrough.dart';

const appVersion = '1.0.0';
const repoUrl = 'github.com/JonathanEDressel/ShutterShuttle-Mobile';

/// Pops `true` if the phone was unpaired.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _store = Store.instance;
  String _name = '';
  bool _videos = true;
  DateTime? _since;
  Pairing? _pairing;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final name = await _store.deviceName();
    final videos = await _store.includeVideos();
    final since = await _store.startFrom();
    final pairing = await _store.pairing();
    if (mounted) {
      setState(() {
        _name = name;
        _videos = videos;
        _since = since;
        _pairing = pairing;
      });
    }
  }

  Future<void> _rename() async {
    final c = TextEditingController(text: _name);
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Phone name'),
        content: TextField(
            controller: c,
            autofocus: true,
            maxLength: 40,
            decoration: const InputDecoration(helperText: 'Shown on your PC next to the photos this phone sends.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Save')),
        ],
      ),
    );
    if (v != null) {
      await _store.setDeviceName(v);
      await _load();
    }
  }

  Future<bool> _confirm(String title, String body, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(yes)),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    TextStyle head = TextStyle(color: p.muted, fontWeight: FontWeight.w800, fontSize: 12.5, letterSpacing: 0.6);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings', style: TextStyle(fontWeight: FontWeight.w800))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
        Padding(padding: const EdgeInsets.fromLTRB(6, 10, 6, 8), child: Text('THIS PHONE', style: head)),
        Card(
          child: Column(children: [
            ListTile(
                leading: const Icon(Icons.smartphone_rounded),
                title: const Text('Phone name'),
                subtitle: Text(_name),
                trailing: const Icon(Icons.edit_rounded),
                onTap: _rename),
            SwitchListTile(
              secondary: const Icon(Icons.movie_rounded),
              title: const Text('Back up videos too'),
              value: _videos,
              onChanged: (v) async {
                await _store.setIncludeVideos(v);
                await _load();
              },
            ),
            SwitchListTile(
              secondary: const Icon(Icons.history_rounded),
              title: const Text('Only photos from now on'),
              subtitle: Text(_since == null
                  ? 'Off: your whole library backs up, oldest first.'
                  : 'Photos taken before ${_since!.month}/${_since!.day}/${_since!.year} are left out.'),
              value: _since != null,
              onChanged: (v) async {
                await _store.setStartFrom(v ? DateTime.now() : null);
                await _load();
              },
            ),
          ]),
        ),
        Padding(padding: const EdgeInsets.fromLTRB(6, 22, 6, 8), child: Text('YOUR PC', style: head)),
        Card(
          child: Column(children: [
            ListTile(
              leading: const Icon(Icons.menu_book_rounded),
              title: const Text('How it works'),
              subtitle: const Text('The quick setup guide, with pictures.'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => showWalkthrough(context),
            ),
            ListTile(
              leading: const Icon(Icons.computer_rounded),
              title: Text(_pairing?.pcName.isNotEmpty == true ? _pairing!.pcName : 'Your PC'),
              subtitle: Text(_pairing == null ? '' : '${_pairing!.host}:${_pairing!.port}'),
            ),
            ListTile(
              leading: const Icon(Icons.restart_alt_rounded),
              title: const Text('Check everything again'),
              subtitle: const Text('Re-checks every photo with the PC. Ones it already has are skipped, not re-sent.'),
              onTap: () async {
                if (!await _confirm('Check everything again?',
                    "Next backup looks at every photo again. Photos already on your PC aren't sent twice.", 'Check again')) {
                  return;
                }
                final done = await DoneSet.open(_pairing?.pcId ?? '');
                await done.clear();
                if (context.mounted) Navigator.pop(context);
              },
            ),
            ListTile(
              leading: Icon(Icons.link_off_rounded, color: p.bad),
              title: Text('Pair with a different PC', style: TextStyle(color: p.bad)),
              onTap: () async {
                if (!await _confirm('Unpair this PC?', 'You can pair again any time by scanning its QR code.', 'Unpair')) return;
                await setAutoBackup(false);
                await _store.setPairing(null);
                if (context.mounted) Navigator.pop(context, true);
              },
            ),
          ]),
        ),
        Padding(padding: const EdgeInsets.fromLTRB(6, 22, 6, 8), child: Text('ABOUT', style: head)),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Image.asset('assets/logo.png', width: 44, height: 44),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('ShutterShuttle $appVersion', style: TextStyle(fontWeight: FontWeight.w900, color: p.ink)),
                  const SizedBox(height: 6),
                  Text(
                    'Free and open source: $repoUrl\n\n'
                    'Private by design: no account, no ads, no analytics, no tracking. '
                    'Your photos go straight from this phone to your own PC over your Wi-Fi, and nowhere else.',
                    style: TextStyle(color: p.muted, height: 1.4),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}
