// The first-run setup walkthrough: a few swipeable steps, each with a real screenshot and an orange ring around the
// thing to look for. Also opened from the pairing screen ("How does this work?") and Settings ("How it works").

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

const _download = 'https://github.com/JonathanEDressel/ShutterShuttle/releases/latest';

class _Step {
  const _Step(this.image, this.onPc, this.title, this.body, {this.link = false});
  final String image;
  final bool onPc;
  final String title;
  final String body;
  final bool link;
}

const _steps = [
  _Step(
    'pc_qr',
    true,
    'Open ShutterShuttle',
    'It shows a QR code like this one. Free for Windows, Mac and Linux.',
    link: true,
  ),
  _Step(
    'phone_scan',
    false,
    'Scan the QR code',
    'Tap “Scan the QR code” and point your camera at it. Your phone and PC need to be on the same Wi-Fi.',
  ),
  _Step(
    'phone_backup',
    false,
    'Tap Back up now',
    'When your phone asks, choose “Allow Full Access” so every photo can go to your PC.',
  ),
  _Step(
    'phone_auto',
    false,
    'Turn on Back up automatically',
    "New photos then go to your PC by themselves whenever you're on its Wi-Fi.",
  ),
  _Step(
    'pc_send',
    true,
    'Send things to your phone',
    'Click “Send to phone” on your PC. Files and text show up in the app under “From your PC”.',
  ),
];

/// Opens the walkthrough as a full-screen page.
Future<void> showWalkthrough(BuildContext context) => Navigator.of(context).push(
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => WalkthroughScreen(onDone: () => Navigator.of(context).pop()),
  ),
);

class WalkthroughScreen extends StatefulWidget {
  const WalkthroughScreen({super.key, required this.onDone});
  final VoidCallback onDone;
  @override
  State<WalkthroughScreen> createState() => _WalkthroughScreenState();
}

class _WalkthroughScreenState extends State<WalkthroughScreen> {
  final _pages = PageController();
  double _page = 0;

  @override
  void initState() {
    super.initState();
    _pages.addListener(() => setState(() => _page = _pages.page ?? 0));
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  int get _index => _page.round();
  bool get _last => _index == _steps.length - 1;

  void _next() {
    if (_last) return widget.onDone();
    _pages.nextPage(duration: const Duration(milliseconds: 380), curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 12, 0),
              child: Row(
                children: [
                  Text(
                    '${_index + 1} of ${_steps.length}',
                    style: TextStyle(color: p.muted, fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  AnimatedOpacity(
                    opacity: _last ? 0 : 1,
                    duration: const Duration(milliseconds: 200),
                    child: TextButton(
                      onPressed: _last ? null : widget.onDone,
                      child: Text('Skip', style: TextStyle(color: p.muted, fontSize: 16)),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _pages,
                itemCount: _steps.length,
                itemBuilder: (context, i) => _StepPage(step: _steps[i], active: i == _index),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < _steps.length; i++)
                  Builder(
                    builder: (_) {
                      final t = (1 - (_page - i).abs()).clamp(0.0, 1.0);
                      return Container(
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        width: 8 + 18 * t,
                        height: 8,
                        decoration: BoxDecoration(
                          color: Palette.accent.withValues(alpha: 0.35 + 0.65 * t),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      );
                    },
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 18, 24, 16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _next,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: Text(_last ? "Let's go 🚀" : 'Next', key: ValueKey(_last)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StepPage extends StatelessWidget {
  const _StepPage({required this.step, required this.active});
  final _Step step;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            // The picture springs in when you land on its step.
            child: TweenAnimationBuilder<double>(
              key: ValueKey(active),
              tween: Tween(begin: active ? 0 : 1, end: 1),
              duration: const Duration(milliseconds: 550),
              curve: Curves.easeOutBack,
              builder: (_, t, child) => Opacity(
                opacity: t.clamp(0.0, 1.0),
                child: Transform.translate(
                  offset: Offset(0, 16 * (1 - t)),
                  child: Transform.scale(scale: 0.92 + 0.08 * t, child: child),
                ),
              ),
              child: Image.asset('assets/walkthrough/${step.image}.png', fit: BoxFit.contain),
            ),
          ),
          const SizedBox(height: 22),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(color: p.cream, borderRadius: BorderRadius.circular(14)),
            child: Text(
              step.onPc ? '💻 On your PC' : '📱 On your phone',
              style: TextStyle(color: p.ink, fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            step.title,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: p.ink),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Text(
              step.body,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, color: p.muted, height: 1.4),
            ),
          ),
          if (step.link)
            TextButton(
              onPressed: () async {
                await Clipboard.setData(const ClipboardData(text: _download));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Link copied. Open it on your PC to download ShutterShuttle.')),
                  );
                }
              },
              child: const Text('Copy the download link', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
