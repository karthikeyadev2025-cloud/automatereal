import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'screens/auth/login_screen.dart';
import 'screens/auth/register_screen.dart';
import 'screens/bv_summary_screen.dart';
import 'screens/catalog_screen.dart';
import 'screens/directs_screen.dart';
import 'screens/earnings_history_screen.dart';
import 'screens/earnings_screen.dart';
import 'screens/emi_screen.dart';
import 'screens/home_screen.dart';
import 'screens/kyc_screen.dart';
import 'screens/more_screen.dart';
import 'screens/notifications_screen.dart';
import 'screens/orders_screen.dart';
import 'screens/plan_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/rewards_screen.dart';
import 'screens/sales_screen.dart';
import 'screens/splash_screen.dart';
import 'screens/team_screen.dart';
import 'screens/welcome_screen.dart';
import 'screens/points_screen.dart';
import 'screens/quote_detail_screen.dart';
import 'screens/quote_form_screen.dart';
import 'screens/quotes_screen.dart';

class _AuthNotifier extends ChangeNotifier {
  late final StreamSubscription _sub;
  _AuthNotifier() {
    _sub = Supabase.instance.client.auth.onAuthStateChange.listen((_) => notifyListeners());
  }
  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}

GoRouter buildRouter() {
  final auth = _AuthNotifier();
  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: auth,
    redirect: (context, state) {
      final loc = state.matchedLocation;
      if (loc == '/splash' || loc == '/welcome') return null;
      final signedIn = Supabase.instance.client.auth.currentSession != null;
      final onAuth = loc == '/login' || loc == '/register';
      if (!signedIn && !onAuth) return '/login';
      if (signedIn && onAuth) return '/';
      return null;
    },
    routes: [
      GoRoute(path: '/splash', builder: (_, _) => const SplashScreen()),
      GoRoute(path: '/welcome', builder: (_, _) => const WelcomeScreen()),
      GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
      GoRoute(path: '/register', builder: (_, s) => RegisterScreen(sponsor: s.uri.queryParameters['ref'])),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => _Shell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [GoRoute(path: '/', builder: (_, _) => const HomeScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/sales', builder: (_, _) => const SalesScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/team', builder: (_, _) => const TeamScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/earnings', builder: (_, _) => const EarningsScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/more', builder: (_, _) => const MoreScreen())]),
        ],
      ),
      GoRoute(path: '/bv', builder: (_, _) => const BvSummaryScreen()),
      GoRoute(path: '/emi', builder: (_, _) => const EmiScreen()),
      GoRoute(path: '/rank', builder: (_, _) => const PlanScreen()),
      GoRoute(path: '/rewards', builder: (_, _) => const RewardsScreen()),
      GoRoute(path: '/catalog', builder: (_, _) => const CatalogScreen()),
      GoRoute(path: '/orders', builder: (_, _) => const OrdersScreen()),
      GoRoute(path: '/kyc', builder: (_, _) => const KycScreen()),
      GoRoute(path: '/profile', builder: (_, _) => const ProfileScreen()),
      GoRoute(path: '/notifications', builder: (_, _) => const NotificationsScreen()),
      GoRoute(path: '/earnings/history', builder: (_, _) => const EarningsHistoryScreen()),
      GoRoute(path: '/directs', builder: (_, _) => const DirectsScreen()),
      GoRoute(path: '/points', builder: (_, _) => const PointsScreen()),
      GoRoute(path: '/quotes', builder: (_, _) => const QuotesScreen()),
      GoRoute(
        path: '/quotes/new',
        builder: (_, s) {
          final x = Map<String, dynamic>.from(s.extra as Map? ?? const {});
          return QuoteFormScreen(
            items: List<Map<String, dynamic>>.from(x['items'] ?? const []),
            package: x['package'],
            plan: x['plan'] ?? 'B2C',
            quote: x['quote'] == null ? null : Map<String, dynamic>.from(x['quote']),
          );
        },
      ),
      GoRoute(path: '/quotes/:id', builder: (_, s) => QuoteDetailScreen(id: s.pathParameters['id']!)),
      GoRoute(path: '/quotes/:id/edit', builder: (_, s) => SalesScreen(editQuote: Map<String, dynamic>.from(s.extra as Map))),
    ],
  );
}

class _Shell extends StatelessWidget {
  final StatefulNavigationShell shell;
  const _Shell({required this.shell});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: shell.currentIndex,
        onDestinationSelected: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.shopping_cart_outlined), selectedIcon: Icon(Icons.shopping_cart_rounded), label: 'Sales'),
          NavigationDestination(icon: Icon(Icons.groups_outlined), selectedIcon: Icon(Icons.groups_rounded), label: 'Team'),
          NavigationDestination(icon: Icon(Icons.account_balance_wallet_outlined), selectedIcon: Icon(Icons.account_balance_wallet_rounded), label: 'Earnings'),
          NavigationDestination(icon: Icon(Icons.grid_view_outlined), selectedIcon: Icon(Icons.grid_view_rounded), label: 'More'),
        ],
      ),
    );
  }
}
