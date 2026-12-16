import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'theme.dart';

/// Version control from the admin panel (Settings → App update).
/// Below min_build the app cannot be used until it is updated; below latest_build an optional prompt shows once a day.
class AppUpdate {
  static bool _shown = false;

  static Future<void> check(BuildContext context) async {
    if (_shown) return;
    try {
      final info = await PackageInfo.fromPlatform();
      // split-per-abi builds add 1000 × abi to the version code
      final build = (int.tryParse(info.buildNumber) ?? 0) % 1000;
      final r = Json.from(await db.rpc('app_info'));
      final latest = (r['latest_build'] as num?)?.toInt() ?? 0;
      final min = (r['min_build'] as num?)?.toInt() ?? 0;
      if (build >= latest) return;

      final force = build < min;
      final prefs = await SharedPreferences.getInstance();
      final today = DateTime.now().toIso8601String().substring(0, 10);
      if (!force && prefs.getString('update_snoozed_$latest') == today) return;

      final url = Platform.isIOS
          ? (r['ios_url'] ?? '').toString()
          : ((r['apk_url'] ?? '').toString().isNotEmpty ? r['apk_url'] : r['play_url'] ?? '').toString();
      if (url.isEmpty || !context.mounted) return;

      _shown = true;
      await showDialog<void>(
        context: context,
        barrierDismissible: !force,
        builder: (ctx) => PopScope(
          canPop: !force,
          child: AlertDialog(
            icon: const Icon(Icons.system_update_rounded, color: RA.teal, size: 44),
            title: Text(force ? 'Update required' : 'New version ${r['latest_version'] ?? ''}'),
            content: Text(
              [
                if (force) 'This version is no longer supported. Please install the latest app to continue.',
                if ((r['notes'] ?? '').toString().isNotEmpty) r['notes'].toString(),
              ].join('\n\n'),
              textAlign: TextAlign.center,
            ),
            actions: [
              if (!force)
                TextButton(
                  onPressed: () {
                    prefs.setString('update_snoozed_$latest', today);
                    Navigator.pop(ctx);
                  },
                  child: const Text('Later'),
                ),
              FilledButton(
                onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
                child: const Text('Update now'),
              ),
            ],
          ),
        ),
      );
      _shown = false;
    } catch (_) {
      // no network or not configured: never block the app
    }
  }
}
