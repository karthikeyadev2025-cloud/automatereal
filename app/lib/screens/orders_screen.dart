import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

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
                          Expanded(child: Text('${bv(o['total_bv'])} BV${o['payment_mode'] != null ? ' · ${o['payment_mode']}' : ''}', style: const TextStyle(color: RA.teal, fontWeight: FontWeight.w600))),
                          Text(inr(o['total']), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                        ]),
                        if (o['status'] == 'confirmed') ...[
                          const SizedBox(height: 10),
                          _Dispatch(o),
                        ],
                        if (o['invoice'] != null) ...[
                          const SizedBox(height: 6),
                          Row(children: [
                            Expanded(
                              child: Text('Invoice ${o['invoice']['invoice_no']}${o['invoice']['cancelled'] == true ? ' (cancelled)' : ''}',
                                  style: const TextStyle(fontSize: 13, color: RA.muted)),
                            ),
                            TextButton(
                              onPressed: () => launchUrl(Uri.parse(Api.documentUrl(o['invoice']['share_key'])), mode: LaunchMode.externalApplication),
                              child: const Text('View'),
                            ),
                            TextButton(
                              onPressed: () => SharePlus.instance.share(ShareParams(
                                  text: 'Tax invoice ${o['invoice']['invoice_no']} for ${o['customer_name']}: ${Api.documentUrl(o['invoice']['share_key'])}')),
                              child: const Text('Share'),
                            ),
                          ]),
                        ],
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

class _Dispatch extends StatelessWidget {
  final Json o;
  const _Dispatch(this.o);

  @override
  Widget build(BuildContext context) {
    const steps = ['pending', 'packed', 'dispatched', 'delivered'];
    const labels = ['Confirmed', 'Packed', 'Dispatched', 'Delivered'];
    final at = steps.indexOf(o['dispatch_status'] ?? 'pending');
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: RA.bg, borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          for (var i = 0; i < steps.length; i++) ...[
            Icon(i <= at ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, size: 18, color: i <= at ? RA.teal : RA.line),
            const SizedBox(width: 3),
            Flexible(child: Text(labels[i], style: TextStyle(fontSize: 11.5, fontWeight: i == at ? FontWeight.w700 : FontWeight.w500, color: i <= at ? RA.navy : RA.muted))),
            if (i < steps.length - 1) Expanded(child: Container(height: 2, margin: const EdgeInsets.symmetric(horizontal: 4), color: i < at ? RA.teal : RA.line)),
          ],
        ]),
        if (o['lr_no'] != null) ...[
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: Text('LR ${o['lr_no']}${o['courier'] != null ? ' · ${o['courier']}' : ''}',
                  style: const TextStyle(fontWeight: FontWeight.w700, color: RA.navy)),
            ),
            IconButton(
              tooltip: 'Copy',
              icon: const Icon(Icons.copy_rounded, size: 18),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: o['lr_no']));
                toast(context, 'LR number copied');
              },
            ),
          ]),
          if (o['dispatched_at'] != null) Text('Dispatched ${dateTime(o['dispatched_at'])}', style: const TextStyle(fontSize: 12.5, color: RA.muted)),
        ] else
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('DVE Automation is preparing this order. The LR number appears here once it ships.', style: TextStyle(fontSize: 12.5, color: RA.muted)),
          ),
      ]),
    );
  }
}
