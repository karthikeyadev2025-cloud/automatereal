import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';

class OrdersScreen extends StatelessWidget {
  const OrdersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: 'My Orders',
      body: Loader<List<Json>>(
        load: Api.myOrders,
        builder: (context, list, refresh) => RefreshIndicator(
          onRefresh: refresh,
          child: list.isEmpty
              ? ListView(children: const [EmptyView(Icons.receipt_long_outlined, 'No orders yet. Create your first B2B sale from the Sales tab.')])
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 24),
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final o = list[i];
                    final items = List<Json>.from(o['items'] ?? []);
                    return SectionCard(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Expanded(child: Text(o['order_no'], style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
                          StatusChip(o['status']),
                        ]),
                        Text('${o['plan']} Plan · ${dateTime(o['created_at'])}', style: const TextStyle(color: RA.muted, fontSize: 13)),
                        const Divider(height: 20),
                        Text('${o['customer_name']} · ${o['customer_phone']}'),
                        const SizedBox(height: 6),
                        for (final it in items) Text('${it['qty']} × ${it['name']}', style: const TextStyle(color: RA.muted, fontSize: 13.5)),
                        const SizedBox(height: 8),
                        Row(children: [
                          Expanded(child: Text('${bv(o['total_bv'])} BV', style: const TextStyle(color: RA.teal, fontWeight: FontWeight.w600))),
                          Text(inr(o['total']), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                        ]),
                        if (o['status'] == 'pending') ...[
                          const SizedBox(height: 6),
                          const Text('Waiting for payment confirmation from the company.', style: TextStyle(color: RA.amber, fontSize: 13)),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              style: TextButton.styleFrom(foregroundColor: RA.red),
                              onPressed: () async {
                                final ok = await showDialog<bool>(
                                  context: context,
                                  builder: (_) => AlertDialog(
                                    title: Text('Cancel ${o['order_no']}?'),
                                    actions: [
                                      TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep')),
                                      TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Cancel order')),
                                    ],
                                  ),
                                );
                                if (ok != true) return;
                                try {
                                  await Api.cancelOrder(o['id']);
                                  refresh();
                                } catch (e) {
                                  if (context.mounted) toast(context, friendlyError(e), error: true);
                                }
                              },
                              child: const Text('Cancel order'),
                            ),
                          ),
                        ],
                      ]),
                    );
                  },
                ),
        ),
      ),
    );
  }
}
