import 'dart:math' as math;

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../theme.dart';
import '../update.dart';

/// Animated brand intro: the house mark draws itself, the signal pulses, then the app opens.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});
  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with TickerProviderStateMixin {
  late final AnimationController _draw = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300))..forward();
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();

  @override
  void initState() {
    super.initState();
    _next();
  }

  Future<void> _next() async {
    final prefs = await SharedPreferences.getInstance();
    await Future.delayed(const Duration(milliseconds: 2100));
    if (!mounted) return;
    await AppUpdate.check(context);
    if (!mounted) return;
    final signedIn = Supabase.instance.client.auth.currentSession != null;
    if (signedIn) {
      context.go('/');
    } else if (prefs.getBool('onboarding_done') != true) {
      context.go('/welcome');
    } else {
      context.go('/login');
    }
  }

  @override
  void dispose() {
    _draw.dispose();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: RA.navyGradient),
        child: Stack(children: [
          // soft rings behind the mark
          Center(
            child: AnimatedBuilder(
              animation: _pulse,
              builder: (_, _) => CustomPaint(size: const Size(320, 320), painter: _Rings(_pulse.value)),
            ),
          ),
          Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              AnimatedBuilder(
                animation: Listenable.merge([_draw, _pulse]),
                builder: (_, _) => CustomPaint(size: const Size(150, 150), painter: _Mark(_draw.value, _pulse.value)),
              ),
              const SizedBox(height: 26),
              FadeTransition(
                opacity: CurvedAnimation(parent: _draw, curve: const Interval(.45, 1, curve: Curves.easeOut)),
                child: SlideTransition(
                  position: Tween(begin: const Offset(0, .3), end: Offset.zero)
                      .animate(CurvedAnimation(parent: _draw, curve: const Interval(.45, 1, curve: Curves.easeOutCubic))),
                  child: Column(children: [
                    Text('REAL', style: heading.copyWith(color: Colors.white, fontSize: 40, letterSpacing: 2, height: 1)),
                    const SizedBox(height: 6),
                    const Text('AUTOMATION',
                        style: TextStyle(fontFamily: 'Poppins', color: RA.tealBright, fontSize: 17, letterSpacing: 7, fontWeight: FontWeight.w500)),
                  ]),
                ),
              ),
            ]),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 54,
            child: FadeTransition(
              opacity: CurvedAnimation(parent: _draw, curve: const Interval(.7, 1)),
              child: Column(children: [
                const Text('Smart homes. Smarter people.', style: TextStyle(color: Color(0xFF9FB3C8), fontSize: 14, letterSpacing: .5)),
                const SizedBox(height: 18),
                SizedBox(
                  width: 120,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(9),
                    child: const LinearProgressIndicator(minHeight: 3, backgroundColor: Color(0x2212A8B8), valueColor: AlwaysStoppedAnimation(RA.tealBright)),
                  ),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

/// The Real Automation mark (roof + R + signal) drawn progressively.
class _Mark extends CustomPainter {
  final double t;
  final double pulse;
  _Mark(this.t, this.pulse);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 1024;
    canvas.scale(s);
    canvas.translate(-44, 54);
    final white = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 62
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final roof = Path()
      ..moveTo(226, 500)
      ..lineTo(512, 268)
      ..lineTo(798, 500);
    final r = Path()
      ..moveTo(372, 790)
      ..lineTo(372, 470)
      ..lineTo(566, 470)
      ..arcToPoint(const Offset(566, 694), radius: const Radius.circular(112))
      ..lineTo(372, 694)
      ..moveTo(540, 694)
      ..lineTo(672, 790);

    _partial(canvas, roof, (t / .45).clamp(0, 1), white);
    _partial(canvas, r, ((t - .2) / .5).clamp(0, 1), white);

    final appear = ((t - .55) / .3).clamp(0.0, 1.0);
    if (appear <= 0) return;
    final teal = Paint()
      ..shader = const LinearGradient(colors: [RA.tealBright, RA.teal]).createShader(const Rect.fromLTWH(640, 120, 260, 260))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 34
      ..strokeCap = StrokeCap.round;
    const dot = Offset(712, 300);
    canvas.drawCircle(dot, 34 * appear, Paint()..shader = teal.shader);
    for (var i = 0; i < 2; i++) {
      final phase = ((pulse + i * .35) % 1);
      final glow = (math.sin(phase * math.pi)).clamp(0.0, 1.0);
      final radius = i == 0 ? 90.0 : 174.0;
      final p = Paint()
        ..shader = teal.shader
        ..style = PaintingStyle.stroke
        ..strokeWidth = 34
        ..strokeCap = StrokeCap.round;
      canvas.saveLayer(null, Paint()..color = Colors.white.withValues(alpha: appear * (.45 + .55 * glow)));
      canvas.drawArc(Rect.fromCircle(center: dot, radius: radius), -math.pi / 2, math.pi / 2, false, p);
      canvas.restore();
    }
  }

  void _partial(Canvas c, Path path, double f, Paint p) {
    if (f <= 0) return;
    for (final m in path.computeMetrics()) {
      c.drawPath(m.extractPath(0, m.length * f), p);
    }
  }

  @override
  bool shouldRepaint(covariant _Mark old) => old.t != t || old.pulse != pulse;
}

class _Rings extends CustomPainter {
  final double v;
  _Rings(this.v);
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    for (var i = 0; i < 3; i++) {
      final f = (v + i / 3) % 1;
      canvas.drawCircle(
        c,
        70 + f * 160,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = RA.tealBright.withValues(alpha: (1 - f) * .18),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _Rings old) => old.v != v;
}
