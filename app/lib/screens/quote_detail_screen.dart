import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

import '../api.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';

class QuoteDetailScreen extends StatefulWidget {
  final String id;
  const QuoteDetailScreen({super.key, required this.id});
  @override
  State<QuoteDetailScreen> createState() => _QuoteDetailScreenState();
}

class _QuoteDetailScreenState extends State<QuoteDetailScreen> {
  final _key = GlobalKey<LoaderState<Json>>();

  String _message(Json q) {
    final c = Json.from(q['consultant'] ?? const {});
    return 'Hello ${q['client_name']},\n\n'
        'Here is your Real Automation smart home quotation ${q['quote_no']} for ${inr(q['total'])} (incl. GST).\n'
        'View or download it here: ${Api.documentUrl(q['share_key'])}\n\n'
        'Valid until ${dateShort(q['valid_until'])}. Call me for any changes.\n'
        '${c['name']} · ${c['phone']}\nReal Automation';
  }

  Future<void> _whatsApp(Json q) async {
    final phone = q['client_phone'].toString().replaceAll(RegExp(r'\D'), '');
    final ok = await launchUrl(Uri.parse('https://wa.me/91${phone.substring(phone.length - 10)}?text=${Uri.encodeComponent(_message(q))}'),
        mode: LaunchMode.externalApplication);
    if (!ok && mounted) toast(context, 'WhatsApp is not installed', error: true);
    if (q['status'] == 'sent' && (q['followups'] as List).length <= 1) {
      await Api.addFollowup(q['id'], status: 'sent', note: 'Sent on WhatsApp', next: DateTime.now().add(const Duration(days: 2))).catchError((_) => <String, dynamic>{});
    }
  }

  Future<void> _followup(Json q) async {
    final res = await showModalBottomSheet<Json>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (_) => _FollowupSheet(quote: q),
    );
    if (res != null) _key.currentState?.refresh();
  }

  Future<void> _order(Json q) async {
    final res = await showModalBottomSheet<Json>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (_) => _OrderSheet(quote: q),
    );
    if (res == null || !mounted) return;
    _key.currentState?.refresh();
    await showDialog(
      context: context,
      builder: (_) => AlertDialog(
        icon: const Icon(Icons.check_circle_rounded, color: RA.green, size: 48),
        title: Text('Order ${res['order_no']} placed'),
        content: Text(
          res['status'] == 'confirmed'
              ? 'Paid with RB Points and confirmed. The tax invoice is ready and DVE Automation will dispatch soon. You will see the LR number here.'
              : 'The order is waiting for payment confirmation from the company.',
          textAlign: TextAlign.center,
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
      ),
    );
  }

  List<Widget> _itemRows(List<Json> items) {
    final out = <Widget>[];
    String? room;
    for (final it in items) {
      if (it['room'] != null && it['room'] != room) {
        room = it['room'];
        out.add(Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 4),
          child: Text(room!, style: const TextStyle(color: RA.teal, fontWeight: FontWeight.w700, fontSize: 13)),
        ));
      }
      out.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 30, child: Text('${it['qty']}×', style: const TextStyle(fontWeight: FontWeight.w700))),
          Expanded(child: Text(it['name'], style: const TextStyle(fontSize: 14))),
          Text(inr(it['line_total']), style: const TextStyle(fontWeight: FontWeight.w600)),
        ]),
      ));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Quote')),
      body: Loader<Json>(
        key: _key,
        load: () => Api.quote(widget.id),
        builder: (context, q, refresh) {
          final items = List<Json>.from(q['items'] ?? const []);
          final follow = List<Json>.from(q['followups'] ?? const []);
          final order = q['order'] == null ? null : Json.from(q['order']);
          final converted = q['status'] == 'converted';
          return RefreshIndicator(
            onRefresh: refresh,
            child: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
              SectionCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(q['quote_no'], style: heading.copyWith(fontSize: 20))),
                    StatusChip(q['status']),
                  ]),
                  Text('${dateTime(q['updated_at'])}${(q['revision'] ?? 1) > 1 ? ' · revision ${q['revision']}' : ''} · valid until ${dateShort(q['valid_until'])}',
                      style: const TextStyle(color: RA.muted, fontSize: 13)),
                  const Divider(height: 22),
                  Text(q['client_name'], style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
                  Text([q['client_phone'], q['client_email']].where((e) => e != null && '$e'.isNotEmpty).join(' · '), style: const TextStyle(color: RA.muted)),
                  if (q['billing_address'] != null)
                    Text([q['billing_address'], q['city'], q['state'], q['pincode']].where((e) => e != null && '$e'.isNotEmpty).join(', '),
                        style: const TextStyle(fontSize: 13.5)),
                  if (q['site_address'] != null) Text('Site: ${q['site_address']}', style: const TextStyle(fontSize: 13.5)),
                  const SizedBox(height: 10),
                  Row(children: [
                    IconButton.filledTonal(
                      onPressed: () => launchUrl(Uri.parse('tel:${q['client_phone']}')),
                      icon: const Icon(Icons.call_rounded),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1DA851), minimumSize: const Size(0, 46)),
                        onPressed: () => _whatsApp(q),
                        icon: const Icon(Icons.chat_rounded),
                        label: const Text('Send on WhatsApp'),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton.filledTonal(
                      tooltip: 'Share link',
                      onPressed: () => SharePlus.instance.share(ShareParams(text: _message(q), subject: 'Quote ${q['quote_no']}')),
                      icon: const Icon(Icons.share_rounded),
                    ),
                    IconButton.filledTonal(
                      tooltip: 'View',
                      onPressed: () => launchUrl(Uri.parse(Api.documentUrl(q['share_key'])), mode: LaunchMode.externalApplication),
                      icon: const Icon(Icons.open_in_new_rounded),
                    ),
                  ]),
                ]),
              ),
              if (order != null)
                SectionCard(
                  color: RA.tealSoft,
                  onTap: () => context.push('/orders'),
                  child: Row(children: [
                    const IconBubble(Icons.local_shipping_rounded, size: 44, bg: Colors.white),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Order ${order['order_no']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text(order['lr_no'] != null
                            ? '${titleCase(order['dispatch_status'])} · LR ${order['lr_no']}${order['courier'] != null ? ' · ${order['courier']}' : ''}'
                            : order['status'] == 'confirmed' ? 'Confirmed · waiting for dispatch' : titleCase(order['status']),
                            style: const TextStyle(color: RA.navy, fontSize: 13.5)),
                      ]),
                    ),
                    const Icon(Icons.chevron_right_rounded),
                  ]),
                ),
              SectionCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const Expanded(child: Text('Products', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: RA.navy))),
                    if (!converted)
                      TextButton.icon(
                        onPressed: () async {
                          final r = await context.push<Json>('/quotes/${q['id']}/edit', extra: q);
                          if (r != null) refresh();
                        },
                        icon: const Icon(Icons.edit_rounded, size: 18),
                        label: const Text('Edit'),
                      ),
                  ]),
                  ..._itemRows(items),
                  const Divider(height: 22),
                  KV('Taxable value', inr(q['taxable_value']), bold: false),
                  KV('GST', inr(q['gst_amount']), bold: false),
                  KV('Total', inr(q['total']), valueColor: RA.navy),
                  KV('In RB Points', rbp(q['total']), bold: false, valueColor: RA.teal),
                ]),
              ),
              if (!converted)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: Row(children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50)),
                        onPressed: () => _followup(q),
                        icon: const Icon(Icons.event_note_rounded, color: RA.teal),
                        label: const Text('Follow-up', style: TextStyle(color: RA.teal)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: RA.teal, minimumSize: const Size(0, 50)),
                        onPressed: () => _order(q),
                        icon: const Icon(Icons.shopping_bag_rounded),
                        label: const Text('Place order'),
                      ),
                    ),
                  ]),
                ),
              if (q['notes'] != null)
                SectionCard(color: RA.amberSoft, child: Text('Note: ${q['notes']}', style: const TextStyle(color: RA.ink))),
              const SectionHeading(Icons.timeline_rounded, 'Lead history'),
              SectionCard(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Column(children: [
                  for (final (i, f) in follow.indexed) ...[
                    if (i > 0) const Divider(height: 1),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.circle, size: 12, color: RA.teal),
                      minLeadingWidth: 14,
                      title: Text(f['note'] ?? titleCase(f['status']), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                      subtitle: Text([dateTime(f['created_at']), if (f['next_follow_up'] != null) 'next ${dateShort(f['next_follow_up'])}'].join(' · '),
                          style: const TextStyle(fontSize: 12.5)),
                      trailing: f['status'] == null ? null : StatusChip(f['status']),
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

class _FollowupSheet extends StatefulWidget {
  final Json quote;
  const _FollowupSheet({required this.quote});
  @override
  State<_FollowupSheet> createState() => _FollowupSheetState();
}

class _FollowupSheetState extends State<_FollowupSheet> {
  late String _status = widget.quote['status'] == 'sent' ? 'follow_up' : widget.quote['status'];
  final _note = TextEditingController();
  DateTime? _next = DateTime.now().add(const Duration(days: 2));
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.of(context).viewInsets.bottom + 24),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Update lead', style: heading.copyWith(fontSize: 20)),
        const SizedBox(height: 12),
        Wrap(spacing: 8, children: [
          for (final s in const [('follow_up', 'Follow-up'), ('won', 'Won'), ('lost', 'Lost')])
            ChoiceChip(label: Text(s.$2), selected: _status == s.$1, onSelected: (_) => setState(() => _status = s.$1)),
        ]),
        const SizedBox(height: 12),
        TextField(controller: _note, maxLines: 2, decoration: const InputDecoration(labelText: 'What happened?', hintText: 'e.g. Site visit done, client wants 2 more panels')),
        const SizedBox(height: 10),
        if (_status == 'follow_up' || _status == 'won')
          OutlinedButton.icon(
            onPressed: () async {
              final d = await showDatePicker(context: context, initialDate: _next ?? DateTime.now(), firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 365)));
              if (d != null) setState(() => _next = d);
            },
            icon: const Icon(Icons.event_rounded),
            label: Text(_next == null ? 'Set next follow-up' : 'Next follow-up ${dayMonth(_next!)}'),
          ),
        const SizedBox(height: 14),
        FilledButton(
          onPressed: _busy
              ? null
              : () async {
                  setState(() => _busy = true);
                  try {
                    final r = await Api.addFollowup(widget.quote['id'], status: _status, note: _note.text, next: _status == 'lost' ? null : _next);
                    if (context.mounted) Navigator.pop(context, r);
                  } catch (e) {
                    if (context.mounted) toast(context, friendlyError(e), error: true);
                    setState(() => _busy = false);
                  }
                },
          child: const Text('Save'),
        ),
      ]),
    );
  }
}

class _OrderSheet extends StatefulWidget {
  final Json quote;
  const _OrderSheet({required this.quote});
  @override
  State<_OrderSheet> createState() => _OrderSheetState();
}

class _OrderSheetState extends State<_OrderSheet> {
  double? _points;
  String _mode = 'RB Points';
  final _ref = TextEditingController();
  final _key = const Uuid().v4();
  bool _busy = false;

  double get _total => toD(widget.quote['total']);

  @override
  void initState() {
    super.initState();
    Api.myPoints().then((p) {
      if (!mounted) return;
      setState(() {
        _points = toD(p['balance']);
        if (_points! < _total) _mode = 'UPI';
      });
    }).catchError((_) {
      if (mounted) setState(() => _points = 0);
    });
  }

  @override
  Widget build(BuildContext context) {
    final enough = (_points ?? 0) >= _total;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.of(context).viewInsets.bottom + 24),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Place order for ${widget.quote['client_name']}', style: heading.copyWith(fontSize: 20)),
        const SizedBox(height: 4),
        Text('${widget.quote['quote_no']} · ${inr(_total)} · ${rbp(_total)}', style: const TextStyle(color: RA.muted)),
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 4, children: [
          ChoiceChip(
            avatar: const Icon(Icons.toll_rounded, size: 18, color: RA.teal),
            label: Text(_points == null ? 'RB Points' : 'RB Points (${bv(_points)})'),
            selected: _mode == 'RB Points',
            onSelected: (_) => setState(() => _mode = 'RB Points'),
          ),
          for (final m in const ['UPI', 'Bank transfer', 'Cash'])
            ChoiceChip(label: Text(m), selected: _mode == m, onSelected: (_) => setState(() => _mode = m)),
        ]),
        const SizedBox(height: 12),
        if (_mode == 'RB Points')
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: enough ? RA.tealSoft : RA.redSoft, borderRadius: BorderRadius.circular(12)),
            child: Text(
              _points == null
                  ? 'Checking your balance…'
                  : enough
                      ? '${bv(_total)} RB Points will be used. Balance after: ${bv(_points! - _total)}. The order is confirmed instantly and sent to DVE Automation for dispatch.'
                      : 'You need ${bv(_total - _points!)} more RB Points. Ask the company for a top-up, or choose another payment mode.',
              style: const TextStyle(fontSize: 13.5),
            ),
          )
        else
          TextField(controller: _ref, decoration: const InputDecoration(labelText: 'Payment reference / UTR (optional)')),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _busy || (_mode == 'RB Points' && !enough)
              ? null
              : () async {
                  setState(() => _busy = true);
                  try {
                    final r = await Api.convertQuote(widget.quote['id'], {'mode': _mode, 'ref': _mode == 'RB Points' ? '' : _ref.text.trim()}, _key);
                    if (context.mounted) Navigator.pop(context, r);
                  } catch (e) {
                    if (context.mounted) toast(context, friendlyError(e), error: true);
                    setState(() => _busy = false);
                  }
                },
          child: Text(_busy ? 'Placing order…' : _mode == 'RB Points' ? 'Pay ${rbp(_total)}' : 'Place order'),
        ),
      ]),
    );
  }
}
