import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';

class EarningsScreen extends StatelessWidget {
  const EarningsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Loader<Json>(
        load: Api.dashboard,
        builder: (context, d, refresh) {
          final w = Json.from(d['wallet']);
          final c = Json.from(d['consultant']);
          return RefreshIndicator(
            color: RA.teal,
            onRefresh: refresh,
            child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
              const BrandBar(),
              PageTitle('Earnings', subtitle: 'Track your rewards, payouts and balance.', onRefresh: refresh),
              SectionCard(
                color: const Color(0xFFF0F5F9),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const CardHeader(icon: Icons.account_balance_wallet_rounded, iconBg: Colors.white, title: 'Current balance', subtitle: 'Shown by the compensation server'),
                  const SizedBox(height: 16),
                  Text(inr(w['current_balance']), style: heading.copyWith(fontSize: 38)),
                  const SizedBox(height: 10),
                  Text(
                    c['payout_verified'] == true
                        ? 'Payout timing depends on settlement and account verification.'
                        : 'Complete KYC and payout details to receive payouts.',
                    style: const TextStyle(color: RA.muted, fontSize: 14.5),
                  ),
                  if (c['payout_verified'] != true) ...[
                    const SizedBox(height: 12),
                    OutlinedButton(onPressed: () => context.push('/kyc'), child: const Text('Complete KYC')),
                  ],
                ]),
              ),
              SectionCard(
                color: RA.amberSoft,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const CardHeader(icon: Icons.lock_rounded, iconBg: Colors.white, title: 'Qualification Wallet', subtitle: 'Reserved Direct Product Sale earnings'),
                  const SizedBox(height: 16),
                  Text(inr(w['reserved']), style: heading.copyWith(fontSize: 38)),
                  const SizedBox(height: 10),
                  Text(
                    c['qualified'] == true
                        ? 'You are qualified. New sale earnings go straight to confirmed earnings.'
                        : 'This amount is protected from payout until you complete your first B2B sale. It moves automatically to confirmed earnings after qualification.',
                    style: const TextStyle(color: RA.muted, fontSize: 14.5),
                  ),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 4),
                child: Row(children: [
                  Expanded(child: Text('Earnings Breakdown', style: heading.copyWith(fontSize: 22))),
                  TextButton(onPressed: () => context.push('/earnings/history'), child: const Text('View history ›', style: TextStyle(color: RA.teal, fontSize: 15))),
                ]),
              ),
              _Breakdown(icon: Icons.trending_up_rounded, title: 'Potential earnings', amount: w['potential'], note: 'Estimated team matching for this week', bg: const Color(0xFFF0F5F9)),
              _Breakdown(icon: Icons.check_circle_rounded, title: 'Confirmed earnings', amount: w['confirmed'], note: 'Recorded by the server', bg: RA.tealSoft),
              _Breakdown(icon: Icons.account_balance_rounded, title: 'Paid till date', amount: w['paid'], note: 'Payments already recorded', bg: const Color(0xFFF1F3F5)),
              _Breakdown(icon: Icons.receipt_long_rounded, title: 'Reversed or adjusted', amount: w['reversed'], note: 'Deductions and reversals', bg: RA.redSoft),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: OutlinedButton.icon(onPressed: () => context.push('/earnings/history'), icon: const Icon(Icons.history_rounded), label: const Text('Earnings & payout history')),
              ),
            ]),
          );
        },
      ),
    );
  }
}

class _Breakdown extends StatelessWidget {
  final IconData icon;
  final String title;
  final dynamic amount;
  final String note;
  final Color bg;
  const _Breakdown({required this.icon, required this.title, required this.amount, required this.note, required this.bg});

  @override
  Widget build(BuildContext context) => SectionCard(
        color: bg,
        child: Row(children: [
          IconBubble(icon, bg: Colors.white, size: 56),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
              Text(inr(amount), style: heading.copyWith(fontSize: 26)),
              Text(note, style: const TextStyle(color: RA.muted)),
            ]),
          ),
        ]),
      );
}
