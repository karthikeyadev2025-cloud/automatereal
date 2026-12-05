import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';

class EarningsHistoryScreen extends StatefulWidget {
  const EarningsHistoryScreen({super.key});
  @override
  State<EarningsHistoryScreen> createState() => _EarningsHistoryScreenState();
}

class _EarningsHistoryScreenState extends State<EarningsHistoryScreen> {
  String? _type;
  final _key = GlobalKey<LoaderState<(List<Json>, List<Json>)>>();

  static const _types = {
    null: 'All',
    'referral': 'Referral',
    'binary_match': 'Matching',
    'retail_margin': 'Retail margin',
    'personal_commission': 'Personal commission',
    'demo_expense': 'Demo expenses',
    'performance_bonus': 'Performance',
    'team_bonus': 'Rank income',
    'royalty_pool': 'Royalty pool',
    'experience_pool': 'Experience pool',
    'reward': 'Rewards',
    'emi_support': 'EMI support',
    'adjustment': 'Adjustments',
  };

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('History'),
          bottom: const TabBar(labelColor: RA.navy, indicatorColor: RA.teal, tabs: [Tab(text: 'Earnings'), Tab(text: 'Payouts')]),
        ),
        body: Loader<(List<Json>, List<Json>)>(
          key: _key,
          load: () async => (await Api.earnings(limit: 200, type: _type), await Api.payouts()),
          builder: (context, d, refresh) => TabBarView(children: [
            Column(children: [
              SizedBox(
                height: 56,
                child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), children: [
                  for (final t in _types.entries)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(label: Text(t.value), selected: _type == t.key, onSelected: (_) {
                        setState(() => _type = t.key);
                        _key.currentState?.refresh();
                      }),
                    ),
                ]),
              ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: refresh,
                  child: d.$1.isEmpty
                      ? ListView(children: const [EmptyView(Icons.account_balance_wallet_outlined, 'No earnings yet.')])
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                          itemCount: d.$1.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (_, i) {
                            final e = d.$1[i];
                            final neg = toD(e['amount']) < 0;
                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(vertical: 4),
                              title: Text(e['note'] ?? titleCase(e['type']), style: const TextStyle(fontWeight: FontWeight.w600)),
                              subtitle: Text([titleCase(e['type']), if (e['from_name'] != null) 'from ${e['from_name']}', dateTime(e['created_at'])].join(' · '),
                                  style: const TextStyle(fontSize: 12.5)),
                              trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                                Text(inr(e['amount']), style: TextStyle(fontWeight: FontWeight.w700, color: neg || e['status'] == 'reversed' ? RA.red : RA.ink)),
                                StatusChip(e['status']),
                              ]),
                            );
                          },
                        ),
                ),
              ),
            ]),
            RefreshIndicator(
              onRefresh: refresh,
              child: d.$2.isEmpty
                  ? ListView(children: const [EmptyView(Icons.account_balance_outlined, 'No payouts yet.')])
                  : ListView(padding: const EdgeInsets.only(bottom: 24), children: [
                      for (final p in d.$2)
                        SectionCard(
                          child: Column(children: [
                            Row(children: [
                              Expanded(child: Text(inr(p['net']), style: heading.copyWith(fontSize: 22))),
                              StatusChip(p['status']),
                            ]),
                            KV('Gross', inr(p['gross']), bold: false),
                            KV('TDS', '− ${inr(p['tds'])}', bold: false),
                            if (toD(p['admin_charge']) > 0) KV('Charges', '− ${inr(p['admin_charge'])}', bold: false),
                            if (p['utr'] != null) KV('UTR', p['utr']),
                            if (p['paid_at'] != null) KV('Paid on', dateTime(p['paid_at']), bold: false),
                          ]),
                        ),
                    ]),
            ),
          ]),
        ),
      ),
    );
  }
}
