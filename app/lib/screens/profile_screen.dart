import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../config.dart';
import '../format.dart';
import '../push.dart';
import '../theme.dart';
import '../widgets/common.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: 'Profile & Settings',
      body: Loader<Json>(
        load: Api.dashboard,
        builder: (context, d, refresh) {
          final c = Json.from(d['consultant']);
          final sponsor = c['sponsor'] as Map?;
          return ListView(padding: const EdgeInsets.only(bottom: 30), children: [
            SectionCard(
              child: Column(children: [
                Row(children: [
                  const IconBubble(Icons.person_rounded, size: 60),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(c['full_name'], style: heading.copyWith(fontSize: 21, color: RA.ink)),
                      Text(c['code'], style: const TextStyle(color: RA.muted)),
                    ]),
                  ),
                  StatusChip(c['status']),
                ]),
                const Divider(height: 26),
                KV('Mobile', '+91 ${c['phone']}'),
                KV('Email', c['email'] ?? '—'),
                KV('City', [c['city'], c['state']].where((e) => e != null && '$e'.isNotEmpty).join(', ')),
                KV('Sponsor', sponsor == null ? 'Company' : '${sponsor['name']} (${sponsor['code']})'),
                KV('Joined', dateShort(c['joined_at'])),
                KV('KYC', titleCase(c['kyc_status'])),
              ]),
            ),
            SectionCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Where should new recruits be placed?', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                const SizedBox(height: 4),
                const Text('Applies when someone joins with your ID and does not choose a team.', style: TextStyle(color: RA.muted, fontSize: 13)),
                const SizedBox(height: 12),
                _LegPicker(initial: c['preferred_leg'] ?? 'auto'),
              ]),
            ),
            SectionCard(
              padding: EdgeInsets.zero,
              child: Column(children: [
                ListTile(
                  leading: const Icon(Icons.password_rounded, color: RA.teal),
                  title: const Text('Change password'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => _changePassword(context),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.privacy_tip_outlined, color: RA.teal),
                  title: const Text('Privacy policy'),
                  trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                  onTap: () => launchUrl(Uri.parse(AppConfig.privacyUrl)),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.delete_forever_outlined, color: RA.red),
                  title: const Text('Delete account', style: TextStyle(color: RA.red)),
                  onTap: () => _deleteAccount(context),
                ),
              ]),
            ),
          ]);
        },
      ),
    );
  }

  Future<void> _changePassword(BuildContext context) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('New password'),
        content: TextField(controller: ctrl, obscureText: true, decoration: const InputDecoration(labelText: 'At least 8 characters')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    if (ctrl.text.length < 8) return toast(context, 'Password must be at least 8 characters', error: true);
    try {
      await Api.changePassword(ctrl.text);
      if (context.mounted) toast(context, 'Password changed');
    } catch (e) {
      if (context.mounted) toast(context, friendlyError(e), error: true);
    }
  }

  Future<void> _deleteAccount(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete your account?'),
        content: const Text(
            'Your login will be closed and personal data removed within 30 days. Sales and payout records that tax law requires us to keep are retained. Any unpaid balance is settled first.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep account')),
          TextButton(style: TextButton.styleFrom(foregroundColor: RA.red), onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await Api.requestDeletion();
      await Push.unregister();
      await Api.signOut();
    } catch (e) {
      if (context.mounted) toast(context, friendlyError(e), error: true);
    }
  }
}

class _LegPicker extends StatefulWidget {
  final String initial;
  const _LegPicker({required this.initial});
  @override
  State<_LegPicker> createState() => _LegPickerState();
}

class _LegPickerState extends State<_LegPicker> {
  late String _v = widget.initial;

  @override
  Widget build(BuildContext context) {
    return Wrap(spacing: 8, children: [
      for (final o in const [('auto', 'Weaker team'), ('A', 'Team A'), ('B', 'Team B')])
        ChoiceChip(
          label: Text(o.$2),
          selected: _v == o.$1,
          onSelected: (_) async {
            final prev = _v;
            setState(() => _v = o.$1);
            try {
              await Api.updateProfile({'preferred_leg': o.$1});
              if (context.mounted) toast(context, 'Saved');
            } catch (e) {
              setState(() => _v = prev);
              if (context.mounted) toast(context, friendlyError(e), error: true);
            }
          },
        ),
    ]);
  }
}
