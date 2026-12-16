import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../api.dart';
import '../config.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';

Future<void> shareReferral(Json c) async {
  final code = c['code'];
  final text = 'Join me at Real Automation and grow with smart home automation.\n\n'
      'My consultant ID: $code\n'
      'Download the app: ${AppConfig.playStoreUrl}\n'
      'Use $code as your sponsor ID when you register.';
  await SharePlus.instance.share(ShareParams(text: text, subject: 'Join Real Automation'));
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Loader<Json>(
        load: Api.dashboard,
        builder: (context, d, refresh) {
          final c = Json.from(d['consultant']);
          final w = Json.from(d['wallet']);
          final wk = Json.from(d['week']);
          final team = Json.from(d['team']);
          final sales = Json.from(d['sales']);
          final emi = Json.from(d['emi']);
          final rewards = Json.from(d['rewards']);
          final carry = Json.from(d['carry']);
          final rank = Json.from(d['rank']);
          final matching = Json.from(d['matching']);
          final perf = Json.from(d['performance']);
          final unread = toD(d['unread']).toInt();
          final first = (c['full_name'] as String).split(' ').first;

          return RefreshIndicator(
            color: RA.teal,
            onRefresh: refresh,
            child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
              const BrandBar(),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
                child: Row(children: [
                  Expanded(child: Text('Home', style: heading.copyWith(fontSize: 28))),
                  IconButton(
                    onPressed: () => context.push('/notifications').then((_) => refresh()),
                    icon: Badge(isLabelVisible: unread > 0, label: Text('$unread'), child: const Icon(Icons.notifications_none_rounded, color: RA.navy, size: 28)),
                  ),
                  IconButton(onPressed: refresh, icon: const Icon(Icons.refresh_rounded, color: RA.teal, size: 28)),
                ]),
              ),

              // welcome card
              SectionCard(
                color: RA.tealSoft,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const Icon(Icons.person_rounded, color: RA.teal, size: 32),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${greeting()}, $first', style: heading.copyWith(fontSize: 21)),
                        Text('Consultant ID: ${c['code']}', style: const TextStyle(color: RA.muted)),
                      ]),
                    ),
                  ]),
                  const SizedBox(height: 14),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    Pill(c['status'] == 'active' ? 'Active consultant' : 'Account ${c['status']}'),
                    Pill(c['kyc_status'] == 'verified' ? 'KYC verified' : 'KYC ${titleCase(c['kyc_status']).toLowerCase()}'),
                    Pill('Payout details: ${c['payout_verified'] == true ? 'verified' : 'unverified'}'),
                  ]),
                  const SizedBox(height: 16),
                  Row(children: [
                    Expanded(
                      flex: 2,
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: c['code']));
                          toast(context, 'Consultant ID copied');
                        },
                        icon: const Icon(Icons.copy_rounded, size: 20),
                        label: const Text('Copy'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 3,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48), backgroundColor: RA.teal),
                        onPressed: () => shareReferral(c),
                        icon: const Icon(Icons.share_rounded, size: 20),
                        label: const Text('Refer on WhatsApp'),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 12),
                  const Text('Smart Homes · Brighter Futures', style: TextStyle(color: RA.navy, fontWeight: FontWeight.w600, fontSize: 15)),
                ]),
              ),

              if (c['kyc_status'] != 'verified')
                SectionCard(
                  color: RA.amberSoft,
                  onTap: () => context.push('/kyc').then((_) => refresh()),
                  child: Row(children: [
                    const Icon(Icons.verified_user_outlined, color: RA.amber),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        c['kyc_status'] == 'submitted'
                            ? 'Your KYC is under review. We will notify you once it is verified.'
                            : c['kyc_status'] == 'rejected'
                                ? 'Your KYC needs changes. Tap to update it.'
                                : 'Complete your KYC to activate your account and receive payouts.',
                        style: const TextStyle(fontWeight: FontWeight.w500),
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded),
                  ]),
                ),

              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  _Quick(icon: Icons.add_shopping_cart_rounded, label: 'New sale', onTap: () => context.go('/sales')),
                  _Quick(icon: Icons.person_add_alt_1_rounded, label: 'Refer', onTap: () => shareReferral(c)),
                  _Quick(icon: Icons.account_tree_rounded, label: 'My team', onTap: () => context.go('/team')),
                  _Quick(icon: Icons.request_quote_rounded, label: 'Quotes', onTap: () => context.push('/quotes')),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
                child: GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  childAspectRatio: 1.15,
                  children: [
                    StatTile(icon: Icons.account_balance_wallet_rounded, label: 'Current balance', value: inr(w['current_balance']), bg: const Color(0xFFF3F7FA), onTap: () => context.go('/earnings')),
                    StatTile(icon: Icons.trending_up_rounded, label: 'Personal B2B BV this week', value: bv(wk['personal_b2b']), bg: RA.tealSoft, onTap: () => context.push('/bv')),
                    StatTile(icon: Icons.groups_rounded, label: 'B2B team BV this week', value: bv(wk['total_b2b_team']), bg: const Color(0xFFF3F7FA), onTap: () => context.push('/bv')),
                    StatTile(icon: Icons.diversity_3_rounded, label: 'Team members', value: count(team['total']), bg: RA.amberSoft, onTap: () => context.go('/team')),
                  ],
                ),
              ),

              // rank, matching and performance
              SectionCard(
                onTap: () => context.push('/rank'),
                child: Column(children: [
                  CardHeader(
                    icon: Icons.workspace_premium_rounded,
                    title: 'Rank: ${rank['name']}',
                    subtitle: toD(rank['percent']) > 0 ? '${bv(rank['percent'])}% team difference income' : 'Your plan progress',
                    trailing: const Icon(Icons.chevron_right_rounded, color: RA.muted),
                  ),
                  const SizedBox(height: 10),
                  KV('Matching bonus', toD(matching['percent']) > 0 ? '${bv(matching['percent'])}%' : 'Need ${List<Json>.from(matching['tiers']).isEmpty ? '-' : List<Json>.from(matching['tiers']).first['min_directs']} directs',
                      valueColor: toD(matching['percent']) > 0 ? RA.teal : RA.amber),
                  KV('Direct sponsors counted', count(matching['directs'])),
                  KV('Performance bonus (${count(perf['window_months'])}-month BV ${bv(perf['cumulative_bv'])})', '+${bv(perf['percent'])}%'),
                  if (rank['next_name'] != null) ...[
                    const SizedBox(height: 8),
                    ProgressLine(toD(rank['next_current_bv']) / (toD(rank['next_required_bv']) == 0 ? 1 : toD(rank['next_required_bv']))),
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text('Next: ${rank['next_name']} · ${bv(rank['next_current_bv'])} / ${bv(rank['next_required_bv'])} BV in ${count(rank['next_window_months'])} months',
                          style: const TextStyle(color: RA.muted, fontSize: 13)),
                    ),
                  ],
                ]),
              ),

              // earnings
              SectionCard(
                child: Column(children: [
                  const CardHeader(icon: Icons.account_balance_wallet_rounded, title: 'Earnings', subtitle: 'Your business rewards'),
                  const SizedBox(height: 10),
                  KV('Qualification wallet', inr(w['reserved'])),
                  KV('Potential earnings (this week)', inr(w['potential'])),
                  KV('Confirmed earnings', inr(w['confirmed'])),
                  KV('Paid till date', inr(w['paid'])),
                  const SizedBox(height: 10),
                  OutlinedButton(onPressed: () => context.go('/earnings'), child: const Text('View earnings', style: TextStyle(color: RA.teal))),
                ]),
              ),

              // business volume
              SectionCard(
                child: Column(children: [
                  CardHeader(icon: Icons.trending_up_rounded, title: 'Business Volume',
                      subtitle: 'Week ${wk['number']} · ${dateShort(wk['start'])} – ${dateShort(wk['end'])}'),
                  const SizedBox(height: 10),
                  KV('Personal B2B BV this week', bv(wk['personal_b2b'])),
                  KV('Total B2B team BV this week', bv(wk['total_b2b_team'])),
                  KV('Team A BV this week', bv(wk['team_a'])),
                  KV('Team B BV this week', bv(wk['team_b'])),
                  KV('Total B2B BV this week', bv(wk['total_b2b'])),
                  const Divider(height: 24),
                  KV('Personal B2C BV this week', bv(wk['personal_b2c'])),
                  KV('B2C team BV this week', bv(wk['b2c_team'])),
                  const Divider(height: 24),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Current carry forward · Team A ${bv(carry['a'])}  |  Team B ${bv(carry['b'])}',
                        style: const TextStyle(color: RA.muted, fontSize: 14.5)),
                  ),
                ]),
              ),

              // sales
              SectionCard(
                child: Column(children: [
                  const CardHeader(icon: Icons.shopping_cart_rounded, title: 'Sales', subtitle: 'Create orders and grow your business'),
                  const SizedBox(height: 10),
                  KV('Next eligible sale', '${sales['next_plan']} Plan', valueColor: RA.teal),
                  KV('Sales access', sales['access'] == true ? 'Active' : 'Inactive', valueColor: sales['access'] == true ? RA.teal : RA.red),
                  const SizedBox(height: 12),
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: RA.teal),
                    onPressed: () => context.go('/sales'),
                    child: const Text('Create new sale'),
                  ),
                ]),
              ),

              // EMI
              SectionCard(
                child: Column(children: [
                  const CardHeader(icon: Icons.credit_card_rounded, title: 'EMI Benefit', subtitle: 'Your eligibility and claims'),
                  const SizedBox(height: 10),
                  KV('Status', emi['unlocked'] == true ? 'Unlocked' : 'Not yet unlocked', valueColor: emi['unlocked'] == true ? RA.green : null),
                  KV('Claims used', '${count(emi['claims_used'])} of ${count(emi['max_claims'])}'),
                  const SizedBox(height: 10),
                  OutlinedButton(onPressed: () => context.push('/emi'), child: const Text('View eligibility', style: TextStyle(color: RA.teal))),
                ]),
              ),

              // rewards
              SectionCard(
                child: Column(children: [
                  const CardHeader(icon: Icons.emoji_events_rounded, title: 'Rewards & Achievements', subtitle: 'Reach higher. Earn more.'),
                  const SizedBox(height: 10),
                  KV('Qualifying BV', bv(rewards['qualifying_bv'])),
                  if (rewards['next_title'] != null)
                    KV('Next: ${rewards['next_title']}', '${bv(rewards['next_required_bv'])} BV', bold: false),
                  const SizedBox(height: 10),
                  OutlinedButton(onPressed: () => context.push('/rewards'), child: const Text('View rewards', style: TextStyle(color: RA.teal))),
                ]),
              ),
            ]),
          );
        },
      ),
    );
  }
}

class _Quick extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _Quick({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) => Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(gradient: RA.navyGradient, borderRadius: BorderRadius.circular(18)),
                child: Icon(icon, color: RA.tealBright, size: 26),
              ),
              const SizedBox(height: 7),
              Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: RA.navy)),
            ]),
          ),
        ),
      );
}
