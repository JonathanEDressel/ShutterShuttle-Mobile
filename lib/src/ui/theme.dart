import 'package:material_ui/material_ui.dart';

// The desktop app's colours.
class Palette {
  const Palette._(this.bg, this.card, this.cream, this.ink, this.muted, this.edge, this.ok, this.bad, this.track);
  final Color bg, card, cream, ink, muted, edge, ok, bad, track;

  static const accent = Color(0xFFF59E0B);
  static const accentDark = Color(0xFFD97706);
  static const deep = Color(0xFFEA580C);
  static const onAccent = Color(0xFF1C1917);

  static const light = Palette._(Color(0xFFFFF8EE), Color(0xFFFFFFFF), Color(0xFFFBEEDA), Color(0xFF1F2937),
      Color(0xFF8A8F98), Color(0xFFF0E2CC), Color(0xFF16A34A), Color(0xFFDC2626), Color(0xFFF3E3C8));
  static const dark = Palette._(Color(0xFF17130F), Color(0xFF231D17), Color(0xFF2D251E), Color(0xFFF3ECE2),
      Color(0xFFA39A8E), Color(0xFF342B23), Color(0xFF22C55E), Color(0xFFF87171), Color(0xFF3A3027));

  static Palette of(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? dark : light;
}

ThemeData buildTheme(Brightness brightness) {
  final p = brightness == Brightness.dark ? Palette.dark : Palette.light;
  final scheme = ColorScheme.fromSeed(seedColor: Palette.accent, brightness: brightness).copyWith(
    primary: Palette.accent,
    onPrimary: Palette.onAccent,
    surface: p.bg,
    onSurface: p.ink,
    error: p.bad,
  );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: p.bg,
    useMaterial3: true,
    appBarTheme: AppBarTheme(backgroundColor: p.bg, foregroundColor: p.ink, elevation: 0, scrolledUnderElevation: 0),
    cardTheme: CardThemeData(
      color: p.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: p.edge)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Palette.accent,
        foregroundColor: Palette.onAccent,
        textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: p.ink,
        backgroundColor: p.cream,
        side: BorderSide.none,
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : null),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.ok : null),
    ),
    snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, backgroundColor: p.ink),
  );
}

String humanSize(int bytes) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var v = bytes.toDouble();
  var i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return i == 0 ? '$bytes B' : '${v.toStringAsFixed(v < 10 ? 1 : 0)} ${units[i]}';
}

String withCommas(int n) {
  final s = n.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

/// The logo, gently bobbing.
class BobbingLogo extends StatefulWidget {
  const BobbingLogo({super.key, this.size = 56});
  final double size;
  @override
  State<BobbingLogo> createState() => _BobbingLogoState();
}

class _BobbingLogoState extends State<BobbingLogo> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, child) => Transform.translate(
            offset: Offset(0, -3 * Curves.easeInOut.transform(_c.value)),
            child: Transform.rotate(angle: 0.04 * (Curves.easeInOut.transform(_c.value) - 0.5), child: child)),
        child: Image.asset('assets/logo.png', width: widget.size, height: widget.size),
      );
}

/// A tap-friendly card with a little press-down bounce.
class Bouncy extends StatefulWidget {
  const Bouncy({super.key, required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;
  @override
  State<Bouncy> createState() => _BouncyState();
}

class _BouncyState extends State<Bouncy> {
  bool _down = false;
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTapDown: widget.onTap == null ? null : (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: widget.onTap,
        child: AnimatedScale(
            scale: _down ? 0.96 : 1, duration: const Duration(milliseconds: 120), curve: Curves.easeOut, child: widget.child),
      );
}
