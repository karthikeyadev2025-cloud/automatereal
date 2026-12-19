import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';

String points(dynamic v) => bv(v, decimals: toD(v) != toD(v).roundToDouble());

class PointsScreen extends StatelessWidget {
  const PointsScreen({super.key});

  static const _kinds = {
    'preload': ('Preloaded points', Icons.card_giftcard_rounded),
    'admin_credit': ('Points added', Icons.add_circle_rounded),
    'admin_debit': ('Points deducted', Icons.remove_circle_rounded),
    'order_payment': ('Paid for order', Icons.shopping_bag_rounded),
    'order_refund': ('Refund for return', Icons.undo_rounded),
  };

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: 'RB Points',
      body: Loader<Json>(
        load: Api.myPoints,
        builder: (context, d, refresh) {
          final history = List<Json>.from(d['history'] ?? const []);
          return RefreshIndicator(
            onRefresh: refresh,
            child: ListView(padding: const EdgeInsets.only(bottom: 28), children: [
              Container(
                margin: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(22),
                  gradient: RA.navyGradient,
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Row(children: [
                    Icon(Icons.toll_rounded, color: RA.tealBright, size: 22),
                    SizedBox(width: 8),
                    Text('Wallet balance', style: TextStyle(color: Color(0xFFC9D6E3), fontSize: 14)),
                  ]),
                  const SizedBox(height: 10),
                  Text(points(d['balance']), style: TextStyle(color: toD(d['balance']) < 0 ? const Color(0xFFFF9F7A) : Colors.white, fontSize: 38, fontWeight: FontWeight.w800)),
                  Text(toD(d['balance']) < 0 ? 'Amount due ₹${points(-toD(d['balance']))}  ·  pay the company to clear it' : 'RB Points  ·  1 point = ₹1',
                      style: TextStyle(color: toD(d['balance']) < 0 ? const Color(0xFFFFC9B5) : const Color(0xFF9FB3C8), fontSize: 13)),
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: RA.tealBright, foregroundColor: RA.navy),
                    onPressed: () => context.go('/sales'),
                    icon: const Icon(Icons.add_shopping_cart_rounded),
                    label: const Text('Buy with RB Points'),
                  ),
                ]),
              ),
              SectionCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('How to add more points', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: RA.navy)),
                  const SizedBox(height: 8),
                  const Text('1.  Pay the company by cash, PhonePe or UPI.\n'
                      '2.  Share your consultant ID and the payment reference.\n'
                      '3.  The company adds the same amount as RB Points. You get a notification.\n'
                      '4.  At checkout, choose "RB Points". The order is confirmed instantly.',
                      style: TextStyle(color: RA.muted, height: 1.55)),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () => launchUrl(Uri.parse('https://wa.me/917993775414?text=${Uri.encodeComponent('Hi, I want to add RB Points to my wallet.')}'),
                        mode: LaunchMode.externalApplication),
                    icon: const Icon(Icons.chat_rounded, color: RA.teal),
                    label: const Text('Ask on WhatsApp', style: TextStyle(color: RA.teal)),
                  ),
                  const SizedBox(height: 4),
                  const Text('RB Points can be used only for Real Automation orders. They cannot be withdrawn as cash or sent to another consultant.',
                      style: TextStyle(color: RA.muted, fontSize: 12)),
                ]),
              ),
              const SectionHeading(Icons.history_rounded, 'History'),
              if (history.isEmpty)
                const EmptyView(Icons.toll_outlined, 'No points activity yet.')
              else
                SectionCard(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  child: Column(children: [
                    for (final (i, h) in history.indexed) ...[
                      if (i > 0) const Divider(height: 1),
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(vertical: 2),
                        leading: Icon(_kinds[h['kind']]?.$2 ?? Icons.toll_rounded, color: toD(h['amount']) < 0 ? RA.red : RA.green),
                        title: Text(_kinds[h['kind']]?.$1 ?? titleCase(h['kind']), style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text([if (h['order_no'] != null) h['order_no'], if (h['collected_via'] != null) h['collected_via'], if (h['note'] != null && h['order_no'] == null) h['note'], dateTime(h['created_at'])].join(' · '),
                            style: const TextStyle(fontSize: 12.5)),
                        trailing: Text('${toD(h['amount']) > 0 ? '+' : ''}${points(h['amount'])}',
                            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: toD(h['amount']) < 0 ? RA.red : RA.green)),
                      ),
                    ],
                  ]),
                ),
            ]),
          );
        },
      ),
    );
  }
}
