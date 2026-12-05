import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';

class PlanScreen extends StatelessWidget {
  const PlanScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: 'My Rank & Plan',
      body: Loader<Json>(
        load: Api.planOverview,
        builder: (context, d, refresh) {
          final ranks = List<Json>.from(d['ranks']);
          final perf = Json.from(d['performance']);
          final slabs = List<Json>.from(perf['slabs']);
          final match = Json.from(d['matching']);
          final tiers = List<Json>.from(match['tiers']);
          final b2b = Json.from(d['b2b']);
          final b2c = Json.from(d['b2c']);
          final pools = Json.from(d['pools']);
          final cum = toD(perf['cumulative_bv']);
          final perfPct = slabs.where((s) => cum >= toD(s['bv'])).fold<double>(0, (m, s) => toD(s['percent']) > m ? toD(s['percent']) : m);
          final current = ranks.where((r) => r['current'] == true).toList();

          return RefreshIndicator(
            onRefresh: refresh,
            child: ListView(padding: const EdgeInsets.only(bottom: 28), children: [
              SectionCard(
                color: RA.navy,
                child: Row(children: [
                  const IconBubble(Icons.workspace_premium_rounded, bg: Color(0x332EE6C9), fg: RA.tealBright, size: 60),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('Your rank', style: TextStyle(color: Color(0xFFC9D6E3))),
                      Text(current.isEmpty ? 'No rank yet' : current.first['name'], style: heading.copyWith(color: Colors.white, fontSize: 24)),
                      Text(current.isEmpty ? 'Reach Team Manager to earn team difference income' : '${bv(current.first['percent'])}% on team B2C BV',
                          style: const TextStyle(color: Color(0xFF9FB3C8), fontSize: 13)),
                    ]),
                  ),
                ]),
              ),

              const SectionHeading(Icons.account_tree_rounded, 'B2B · Matching bonus', note: 'Weekly, smaller team × %'),
              SectionCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text('Your matching: ${bv(match['percent'])}%', style: heading.copyWith(fontSize: 20))),
                    Text('${count(match['directs'])} directs', style: const TextStyle(color: RA.muted)),
                  ]),
                  const SizedBox(height: 10),
                  for (final t in tiers)
                    _tierRow('${t['min_directs']}+ direct sponsors', '${bv(t['percent'])}%', toD(match['directs']) >= toD(t['min_directs'])),
                  const SizedBox(height: 6),
                  Text(
                    'Self discount ${bv(b2b['self_discount'])}% (DP) · Referral ${bv(b2b['referral'])}% of BV to your sponsor'
                    '${match['requires_each_leg'] == true ? ' · need a direct on both teams' : ''}',
                    style: const TextStyle(color: RA.muted, fontSize: 13),
                  ),
                ]),
              ),

              const SectionHeading(Icons.storefront_rounded, 'B2C · Customer sales'),
              SectionCard(
                child: Column(children: [
                  KV('Retail margin', '${bv(b2c['retail_margin'])}% of sale'),
                  KV('Personal commission', '${bv(b2c['personal_commission'])}% of BV'),
                  KV('Demo expenses', '${bv(b2c['demo_expense'])}% of BV'),
                ]),
              ),

              SectionHeading(Icons.speed_rounded, 'Performance bonus', note: '${count(perf['window_months'])}-month cumulative BV'),
              SectionCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text('${bv(cum)} BV', style: heading.copyWith(fontSize: 22))),
                    Text('+${bv(perfPct)}%', style: heading.copyWith(fontSize: 22, color: RA.teal)),
                  ]),
                  Text('This month ${bv(perf['month_bv'])} BV', style: const TextStyle(color: RA.muted)),
                  const SizedBox(height: 10),
                  for (final s in slabs) _tierRow('${bv(s['bv'])} BV', '+${bv(s['percent'])}%', cum >= toD(s['bv'])),
                ]),
              ),

              const SectionHeading(Icons.military_tech_rounded, 'Ranks', note: 'Personal + team B2C BV'),
              for (final r in ranks)
                SectionCard(
                  color: r['current'] == true ? RA.tealSoft : null,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Icon(r['achieved'] == true ? Icons.verified_rounded : Icons.radio_button_unchecked_rounded,
                          color: r['achieved'] == true ? RA.teal : RA.line),
                      const SizedBox(width: 10),
                      Expanded(child: Text(r['name'], style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
                      Text('${bv(r['percent'])}%', style: heading.copyWith(fontSize: 18, color: RA.teal)),
                    ]),
                    const SizedBox(height: 8),
                    if (r['achieved'] != true) ...[
                      ProgressLine(toD(r['my_bv']) / (toD(r['required_bv']) == 0 ? 1 : toD(r['required_bv']))),
                      const SizedBox(height: 6),
                    ],
                    Text('${bv(r['my_bv'])} / ${bv(r['required_bv'])} BV in ${count(r['window_months'])} months',
                        style: const TextStyle(color: RA.muted, fontSize: 13)),
                  ]),
                ),

              const SectionHeading(Icons.diversity_1_rounded, 'Company pools', note: 'Shared every month'),
              SectionCard(
                child: Column(children: [
                  KV('Royalty pool', '${bv(pools['royalty_percent'])}% of company BV'),
                  KV('Shared by', '${pools['royalty_min_rank'] ?? 'Top ranks'} and above', bold: false),
                  KV('Experience centre pool', '${bv(pools['experience_percent'])}% of B2C BV'),
                  KV('Your experience centre', pools['is_experience_centre'] == true ? 'Yes' : 'No', bold: false),
                ]),
              ),
            ]),
          );
        },
      ),
    );
  }

  Widget _tierRow(String l, String v, bool done) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          Icon(done ? Icons.check_circle_rounded : Icons.circle_outlined, size: 18, color: done ? RA.teal : RA.line),
          const SizedBox(width: 10),
          Expanded(child: Text(l, style: const TextStyle(fontSize: 15))),
          Text(v, style: TextStyle(fontWeight: FontWeight.w700, color: done ? RA.teal : RA.muted)),
        ]),
      );
}
