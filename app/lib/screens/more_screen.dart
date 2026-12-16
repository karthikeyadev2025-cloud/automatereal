import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../config.dart';
import '../push.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'home_screen.dart';

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final items = <(IconData, String, String, String)>[
      (Icons.request_quote_rounded, 'Quotes & Leads', 'Client quotes, follow-ups and orders', '/quotes'),
      (Icons.toll_rounded, 'RB Points', 'Wallet balance, history and how to add points', '/points'),
      (Icons.workspace_premium_rounded, 'My Rank & Plan', 'Rank, matching %, performance slab and pools', '/rank'),
      (Icons.bar_chart_rounded, 'Business Volume Summary', 'Week, month, lifetime or any date range', '/bv'),
      (Icons.credit_card_rounded, 'EMI Benefits', 'Eligibility, qualifying BV and claims', '/emi'),
      (Icons.emoji_events_rounded, 'Rewards & Achievements', 'Milestones and your progress', '/rewards'),
      (Icons.inventory_2_rounded, 'Product Catalog', 'Browse and share products', '/catalog'),
      (Icons.receipt_long_rounded, 'My Orders', 'Sales you created and their status', '/orders'),
      (Icons.person_add_alt_1_rounded, 'My Direct Referrals', 'Consultants you sponsored', '/directs'),
      (Icons.history_rounded, 'Earnings History', 'Every credit, reversal and payout', '/earnings/history'),
      (Icons.verified_user_rounded, 'KYC & Payout Details', 'PAN, bank account and documents', '/kyc'),
      (Icons.notifications_rounded, 'Notifications', 'Updates from Real Automation', '/notifications'),
      (Icons.account_circle_rounded, 'Profile & Settings', 'Account, password and preferences', '/profile'),
    ];

    return SafeArea(
      child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        const BrandBar(),
        const PageTitle('More'),
        const SizedBox(height: 6),
        for (final i in items)
          SectionCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            onTap: () => context.push(i.$4),
            child: Row(children: [
              IconBubble(i.$1, size: 46),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(i.$2, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                  Text(i.$3, style: const TextStyle(color: RA.muted, fontSize: 13)),
                ]),
              ),
              const Icon(Icons.chevron_right_rounded, color: RA.muted),
            ]),
          ),
        SectionCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          onTap: () async {
            final d = await Api.dashboard();
            await shareReferral(Json.from(d['consultant']));
          },
          child: const Row(children: [
            IconBubble(Icons.share_rounded, size: 46, bg: RA.amberSoft, fg: RA.amber),
            SizedBox(width: 14),
            Expanded(child: Text('Invite a consultant', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
            Icon(Icons.chevron_right_rounded, color: RA.muted),
          ]),
        ),
        SectionCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Need help?', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: OutlinedButton.icon(onPressed: () => launchUrl(Uri.parse('tel:${AppConfig.supportPhone}')), icon: const Icon(Icons.call_rounded), label: const Text('Call'))),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => launchUrl(Uri.parse('https://wa.me/${AppConfig.supportPhone.replaceAll('+', '')}'), mode: LaunchMode.externalApplication),
                  icon: const Icon(Icons.chat_rounded),
                  label: const Text('WhatsApp'),
                ),
              ),
            ]),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: RA.red, minimumSize: const Size.fromHeight(48)),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (_) => AlertDialog(
                  title: const Text('Sign out?'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                    TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Sign out')),
                  ],
                ),
              );
              if (ok == true) {
                await Push.unregister();
                await Api.signOut();
              }
            },
            icon: const Icon(Icons.logout_rounded),
            label: const Text('Sign out'),
          ),
        ),
        const Center(child: Text('Real Automation · v1.1.4', style: TextStyle(color: RA.muted, fontSize: 12))),
        const SizedBox(height: 4),
        const Center(child: Text('Designed & developed by Karthikeya Dev · Nikki Technologies', style: TextStyle(color: RA.muted, fontSize: 11))),
      ]),
    );
  }
}
