import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../pc_client.dart';
import '../store.dart';
import 'theme.dart';
import 'walkthrough.dart';

/// First run (or "Pair with a different PC"): scan the QR code ShutterShuttle shows on the PC.
class PairScreen extends StatefulWidget {
  const PairScreen({super.key, required this.onPaired});
  final VoidCallback onPaired;
  @override
  State<PairScreen> createState() => _PairScreenState();
}

class _PairScreenState extends State<PairScreen> {
  bool _working = false;
  String _error = '';

  Future<void> _pairWith(String link) async {
    final p = Pairing.fromLink(link);
    if (p == null) {
      setState(() => _error = "That isn't a ShutterShuttle link. It looks like http://192.168.1.20:8765/?k=…");
      return;
    }
    setState(() {
      _working = true;
      _error = '';
    });
    final hello = await sayHello(p.host, p.port, p.key, timeout: const Duration(seconds: 5));
    if (!mounted) return;
    if (hello == null) {
      setState(() {
        _working = false;
        _error = "Couldn't reach ShutterShuttle at ${p.host}. Make sure it's open on your PC, your phone is on the "
            'same Wi-Fi, and (on iPhone) Local Network is allowed for ShutterShuttle in Settings.';
      });
      return;
    }
    await Store.instance.setPairing(p.copyWith(pcId: hello.id, pcName: hello.name));
    if (!mounted) return;
    widget.onPaired();
  }

  Future<void> _scan() async {
    final link = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const _ScannerPage()));
    if (link != null) await _pairWith(link);
  }

  Future<void> _paste() async {
    final controller = TextEditingController();
    final link = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Paste the link'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(hintText: 'http://192.168.1.20:8765/?k=…'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('Connect')),
        ],
      ),
    );
    if (link != null && link.trim().isNotEmpty) await _pairWith(link);
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 36, 24, 24),
          children: [
            const Center(child: BobbingLogo(size: 104)),
            const SizedBox(height: 18),
            Text('ShutterShuttle',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 32, fontWeight: FontWeight.w900, color: p.ink, letterSpacing: -0.5)),
            const SizedBox(height: 8),
            Text('Your photos, backed up to your own PC.\nNo cloud, no account, no tracking.',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 16, color: p.muted, height: 1.4)),
            const SizedBox(height: 30),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _step(context, '1', 'Open ShutterShuttle on your PC',
                      'Free for Windows, Mac and Linux: github.com/JonathanEDressel/ShutterShuttle'),
                  const SizedBox(height: 14),
                  _step(context, '2', 'Scan the QR code it shows', 'Your phone and PC need to be on the same Wi-Fi.'),
                ]),
              ),
            ),
            const SizedBox(height: 22),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: _working
                  ? const Padding(
                      key: ValueKey('busy'),
                      padding: EdgeInsets.all(14),
                      child: Center(child: CircularProgressIndicator(color: Palette.accent)))
                  : FilledButton.icon(
                      key: const ValueKey('scan'),
                      onPressed: _scan,
                      icon: const Icon(Icons.qr_code_scanner_rounded, size: 26),
                      label: const Text('Scan the QR code')),
            ),
            const SizedBox(height: 10),
            TextButton(onPressed: _working ? null : _paste, child: const Text('Paste the link instead')),
            TextButton(
                onPressed: () => showWalkthrough(context),
                child: Text('How does this work?', style: TextStyle(color: p.muted))),
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              child: _error.isEmpty
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(_error, textAlign: TextAlign.center, style: TextStyle(color: p.bad, height: 1.35)),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _step(BuildContext context, String n, String title, String sub) {
    final p = Palette.of(context);
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        width: 30,
        height: 30,
        alignment: Alignment.center,
        decoration: const BoxDecoration(color: Palette.accent, shape: BoxShape.circle),
        child: Text(n, style: const TextStyle(fontWeight: FontWeight.w900, color: Palette.onAccent)),
      ),
      const SizedBox(width: 14),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: p.ink)),
          const SizedBox(height: 2),
          Text(sub, style: TextStyle(color: p.muted, height: 1.3)),
        ]),
      ),
    ]);
  }
}

class _ScannerPage extends StatefulWidget {
  const _ScannerPage();
  @override
  State<_ScannerPage> createState() => _ScannerPageState();
}

class _ScannerPageState extends State<_ScannerPage> {
  bool _done = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
          backgroundColor: Colors.black, foregroundColor: Colors.white, title: const Text('Scan the QR code on your PC')),
      body: Stack(children: [
        MobileScanner(
          onDetect: (capture) {
            if (_done) return;
            for (final b in capture.barcodes) {
              final v = b.rawValue ?? '';
              if (Pairing.fromLink(v) != null) {
                _done = true;
                Navigator.of(context).pop(v);
                return;
              }
            }
          },
        ),
        Center(
          child: Container(
            width: 250,
            height: 250,
            decoration: BoxDecoration(
                border: Border.all(color: Palette.accent, width: 4), borderRadius: BorderRadius.circular(28)),
          ),
        ),
      ]),
    );
  }
}
