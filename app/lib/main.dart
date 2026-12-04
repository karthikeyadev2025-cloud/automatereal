import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'push.dart';
import 'router.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    systemNavigationBarColor: Colors.white,
    systemNavigationBarIconBrightness: Brightness.dark,
  ));

  if (!AppConfig.isConfigured) {
    runApp(const _MissingConfig());
    return;
  }
  await Supabase.initialize(url: AppConfig.supabaseUrl, publishableKey: AppConfig.supabaseAnonKey);
  unawaited(Push.init().then((_) {
    if (Supabase.instance.client.auth.currentSession != null) Push.register();
  }));

  runApp(const RealAutomationApp());
}

class RealAutomationApp extends StatefulWidget {
  const RealAutomationApp({super.key});

  @override
  State<RealAutomationApp> createState() => _RealAutomationAppState();
}

class _RealAutomationAppState extends State<RealAutomationApp> {
  late final router = buildRouter();
  StreamSubscription<String>? _taps;

  @override
  void initState() {
    super.initState();
    _taps = Push.taps.listen((route) {
      if (!route.startsWith('/')) return;
      const tabs = {'/', '/sales', '/team', '/earnings', '/more'};
      tabs.contains(route) ? router.go(route) : router.push(route);
    });
  }

  @override
  void dispose() {
    _taps?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Real Automation',
      debugShowCheckedModeBanner: false,
      theme: RA.theme(),
      routerConfig: router,
    );
  }
}

class _MissingConfig extends StatelessWidget {
  const _MissingConfig();
  @override
  Widget build(BuildContext context) => const MaterialApp(
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('Build with --dart-define-from-file=env.json (SUPABASE_URL and SUPABASE_ANON_KEY).', textAlign: TextAlign.center),
            ),
          ),
        ),
      );
}
