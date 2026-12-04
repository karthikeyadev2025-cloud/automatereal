import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';

class EmiScreen extends StatefulWidget {
  const EmiScreen({super.key});
  @override
  State<EmiScreen> createState() => _EmiScreenState();
}

class _EmiScreenState extends State<EmiScreen> {
  bool _rules = false;

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: 'EMI Benefits',
      body: Loader<Json>(
        load: Api.emi,
        builder: (context, d, refresh) {
          final unlocked = d['unlocked'] == true;
          final q = toD(d['qualifying_bv']);
          final req = toD(d['required_bv']);
          final pct = req == 0 ? 0.0 : (q / req).clamp(0, 1).toDouble();
          final slabs = List<Json>.from(d['slabs']);
          final claims = List<Json>.from(d['claims']);
          return RefreshIndicator(
            onRefresh: refresh,
            child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Text('Track your EMI eligibility, qualifying BV and claim usage.', style: TextStyle(color: RA.muted, fontSize: 15)),
              ),
              SectionCard(
                color: unlocked ? RA.tealSoft : RA.amberSoft,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    IconBubble(unlocked ? Icons.lock_open_rounded : Icons.lock_rounded, bg: Colors.white, fg: unlocked ? RA.green : RA.amber, size: 64),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('STATUS', style: TextStyle(color: RA.muted, letterSpacing: 1.2, fontWeight: FontWeight.w600)),
                        Text(unlocked ? 'Unlocked' : 'Not Yet Unlocked', style: heading.copyWith(fontSize: 24, color: RA.ink)),
                        Text(
                          unlocked
                              ? 'Monthly EMI support is active. Claims are created from your monthly matched BV.'
                              : 'Complete the ${d['milestone'] ?? 'Car Down Payment'} milestone to unlock EMI benefits.',
                          style: const TextStyle(color: RA.muted, fontSize: 14.5),
                        ),
                      ]),
                    ),
                  ]),
                  const SizedBox(height: 18),
                  const Text('Your Qualifying Achievement BV', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                  const SizedBox(height: 8),
                  Text('${bv(q, decimals: true)} BV / ${bv(req, decimals: true)} required BV', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                  const SizedBox(height: 12),
                  ProgressLine(pct),
                  const SizedBox(height: 8),
                  Text('${(pct * 100).toStringAsFixed(0)}% complete', style: const TextStyle(color: RA.muted)),
                ]),
              ),
              const SectionHeading(Icons.account_balance_wallet_rounded, 'Benefit Summary', note: 'All details at a glance'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Row(children: [
                  Expanded(child: MiniStat(icon: Icons.trending_up_rounded, label: 'Qualifying EMI BV (this month)', value: bv(d['month_bv'], decimals: true))),
                  const SizedBox(width: 12),
                  Expanded(child: MiniStat(icon: Icons.receipt_rounded, label: 'Claims Used', value: count(d['claims_used']))),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Row(children: [
                  Expanded(child: MiniStat(icon: Icons.layers_rounded, label: 'Maximum Claims Allowed', value: count(d['max_claims']), bg: const Color(0xFFF1F3F5))),
                  const SizedBox(width: 12),
                  Expanded(child: MiniStat(icon: Icons.pie_chart_rounded, label: 'Remaining Claims', value: count(d['remaining']), bg: const Color(0xFFE3F6EE))),
                ]),
              ),
              SectionCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const CardHeader(icon: Icons.help_rounded, title: 'How EMI Benefits Work', subtitle: 'Simple steps to get started'),
                  const SizedBox(height: 14),
                  _step(1, 'EMI benefits unlock after the configured Car Down Payment achievement is approved.'),
                  _step(2, 'Each approved claim counts against the maximum claim limit.'),
                  _step(3, 'Only the server can decide claim eligibility and approval.'),
                  const SizedBox(height: 6),
                  OutlinedButton(onPressed: () => setState(() => _rules = !_rules), child: Text(_rules ? 'Hide Eligibility Rules' : 'Show Eligibility Rules', style: const TextStyle(color: RA.teal))),
                  if (_rules) ...[
                    const SizedBox(height: 12),
                    for (final s in slabs)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text('•  ${s['title']}: ${bv(s['required_bv'], decimals: true)} BV → ${inr(s['amount'])}', style: const TextStyle(fontSize: 15.5)),
                      ),
                    const Text('Monthly matched BV decides the slab for that month.', style: TextStyle(color: RA.muted, fontSize: 13)),
                  ],
                ]),
              ),
              if (claims.isNotEmpty) ...[
                const SectionHeading(Icons.receipt_long_rounded, 'Your claims'),
                for (final c in claims)
                  SectionCard(
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(dateShort(c['month']).substring(3), style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text('${bv(c['bv'])} BV', style: const TextStyle(color: RA.muted)),
                          if (c['note'] != null) Text(c['note'], style: const TextStyle(color: RA.muted, fontSize: 12.5)),
                        ]),
                      ),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text(inr(c['amount']), style: const TextStyle(fontWeight: FontWeight.w700)),
                        StatusChip(c['status']),
                      ]),
                    ]),
                  ),
              ],
            ]),
          );
        },
      ),
    );
  }

  Widget _step(int n, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: RA.tealSoft, shape: BoxShape.circle),
            child: Text('$n', style: const TextStyle(color: RA.teal, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 15.5, height: 1.4))),
        ]),
      );
}
