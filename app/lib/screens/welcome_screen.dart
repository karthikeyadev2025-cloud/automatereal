import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme.dart';

/// First launch walkthrough: three short pages, then sign in or register.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});
  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  final _pc = PageController();
  int _i = 0;

  static const _pages = [
    (Icons.home_work_rounded, 'Sell smart homes', 'Touch switch boards, touch panels, curtain and gate automation. Create B2B and B2C orders in seconds.'),
    (Icons.account_tree_rounded, 'Build your team', 'Invite people with your consultant ID. Grow Team A and Team B and watch your network live.'),
    (Icons.workspace_premium_rounded, 'Earn and grow', 'Weekly matching, B2C commissions, ranks, kit and car rewards, all tracked in one place.'),
  ];

  Future<void> _done(String to) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('onboarding_done', true);
    if (mounted) context.go(to);
  }

  @override
  Widget build(BuildContext context) {
    final last = _i == _pages.length - 1;
    return Scaffold(
      backgroundColor: RA.navyDeep,
      body: Container(
        decoration: const BoxDecoration(gradient: RA.navyGradient),
        child: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
              child: Row(children: [
                Image.asset('assets/images/logo-dark.png', height: 38),
                const Spacer(),
                if (!last)
                  TextButton(onPressed: () => _done('/login'), child: const Text('Skip', style: TextStyle(color: Color(0xFF9FB3C8), fontSize: 15))),
              ]),
            ),
            Expanded(
              child: PageView.builder(
                controller: _pc,
                itemCount: _pages.length,
                onPageChanged: (i) => setState(() => _i = i),
                itemBuilder: (_, i) {
                  final p = _pages[i];
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Container(
                        width: 190,
                        height: 190,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(colors: [RA.tealBright.withValues(alpha: .28), RA.teal.withValues(alpha: .04)]),
                          border: Border.all(color: RA.tealBright.withValues(alpha: .35), width: 1.5),
                        ),
                        child: Icon(p.$1, size: 86, color: RA.tealBright),
                      ),
                      const SizedBox(height: 40),
                      Text(p.$2, textAlign: TextAlign.center, style: heading.copyWith(color: Colors.white, fontSize: 28)),
                      const SizedBox(height: 14),
                      Text(p.$3, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFC9D6E3), fontSize: 16, height: 1.5)),
                    ]),
                  );
                },
              ),
            ),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var i = 0; i < _pages.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  width: i == _i ? 26 : 8,
                  height: 8,
                  decoration: BoxDecoration(color: i == _i ? RA.tealBright : const Color(0x449FB3C8), borderRadius: BorderRadius.circular(9)),
                ),
            ]),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
              child: last
                  ? Column(children: [
                      FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: RA.teal),
                        onPressed: () => _done('/register'),
                        child: const Text('Join with a sponsor ID'),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Color(0x669FB3C8))),
                        onPressed: () => _done('/login'),
                        child: const Text('I already have an account'),
                      ),
                    ])
                  : FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: RA.teal),
                      onPressed: () => _pc.nextPage(duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic),
                      child: const Text('Next'),
                    ),
            ),
          ]),
        ),
      ),
    );
  }
}
