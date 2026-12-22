import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'src/background.dart';
import 'src/store.dart';
import 'src/ui/home_screen.dart';
import 'src/ui/pair_screen.dart';
import 'src/ui/theme.dart';
import 'src/ui/walkthrough.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await initBackground();
    unawaited(refreshSchedule());
  } catch (_) {
    // Background backup unavailable: everything else still works.
  }
  final paired = await Store.instance.pairing() != null;
  final seen = await Store.instance.seenWalkthrough();
  runApp(ShutterShuttleApp(paired: paired, showWalkthrough: !seen));
}

class ShutterShuttleApp extends StatefulWidget {
  const ShutterShuttleApp({super.key, required this.paired, this.showWalkthrough = false});
  final bool paired;
  final bool showWalkthrough;
  @override
  State<ShutterShuttleApp> createState() => _ShutterShuttleAppState();
}

class _ShutterShuttleAppState extends State<ShutterShuttleApp> {
  late bool _paired = widget.paired;
  late bool _walk = widget.showWalkthrough;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'ShutterShuttle',
    debugShowCheckedModeBanner: false,
    theme: buildTheme(Brightness.light),
    darkTheme: buildTheme(Brightness.dark),
    home: AnimatedSwitcher(
      duration: const Duration(milliseconds: 350),
      child: _walk
          ? WalkthroughScreen(
              key: const ValueKey('walk'),
              onDone: () {
                Store.instance.setSeenWalkthrough();
                setState(() => _walk = false);
              },
            )
          : _paired
          ? HomeScreen(key: const ValueKey('home'), onUnpaired: () => setState(() => _paired = false))
          : PairScreen(key: const ValueKey('pair'), onPaired: () => setState(() => _paired = true)),
    ),
  );
}
