import 'package:cached_network_image/cached_network_image.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../api.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';

class SalesScreen extends StatefulWidget {
  /// When set, the cart starts from this quote and "Update quote" saves a new revision.
  final Json? editQuote;
  const SalesScreen({super.key, this.editQuote});
  @override
  State<SalesScreen> createState() => _SalesScreenState();
}

class _SalesScreenState extends State<SalesScreen> {
  Json? _dash;
  List<Json>? _products;
  Object? _error;
  String _plan = 'B2B';
  final Map<int, int> _qty = {};
  List<Json> _packages = const [];
  String? _package;
  bool get _editing => widget.editQuote != null;
  // stays the same across retries of the same order so a timeout never creates a duplicate
  String _orderKey = const Uuid().v4();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final d = await Api.dashboard();
      final plans = List<String>.from(d['sales']['plans']);
      if (_editing) {
        _plan = widget.editQuote!['plan'] ?? 'B2C';
      } else if (!plans.contains(_plan)) {
        _plan = plans.first;
      }
      final p = await Api.products(plan: _plan);
      final pk = await Api.packages().catchError((_) => <Json>[]);
      if (!mounted) return;
      setState(() {
        _dash = d;
        _products = p;
        _packages = pk;
        if (_editing && _qty.isEmpty) {
          _package = widget.editQuote!['package_key'];
          for (final it in List<Json>.from(widget.editQuote!['items'] ?? const [])) {
            final id = it['product_id'] as int;
            _qty[id] = (_qty[id] ?? 0) + (it['qty'] as int);
          }
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _switchPlan(String plan) async {
    setState(() {
      _plan = plan;
      _products = null;
      _qty.clear();
      _package = null;
    });
    try {
      final p = await Api.products(plan: plan);
      if (mounted) setState(() => _products = p);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  double get _subtotal => _qty.entries.fold(0, (s, e) => s + toD(_products!.firstWhere((p) => p['id'] == e.key)['price']) * e.value);
  double get _bv => _qty.entries.fold(0, (s, e) => s + toD(_products!.firstWhere((p) => p['id'] == e.key)['bv']) * e.value);
  double get _mrp => _qty.entries.fold(0, (s, e) => s + toD(_products!.firstWhere((p) => p['id'] == e.key)['mrp']) * e.value);

  void _applyPackage(Json pk) {
    final next = <int, int>{};
    for (final r in List<Json>.from(pk['rooms'] ?? const [])) {
      for (final it in List<Json>.from(r['items'] ?? const [])) {
        final id = it['product_id'] as int;
        if (_products!.any((p) => p['id'] == id)) next[id] = (next[id] ?? 0) + (it['qty'] as int);
      }
    }
    setState(() {
      _qty
        ..clear()
        ..addAll(next);
      _package = pk['key'];
    });
    toast(context, '${pk['name']} added: ${next.values.fold(0, (a, b) => a + b)} items. Change anything you like.');
  }

  List<Json> get _cartItems => _qty.entries.where((e) => e.value > 0).map((e) => <String, dynamic>{'product_id': e.key, 'qty': e.value}).toList();

  Future<void> _quote() async {
    final saved = await context.push<Json>('/quotes/new', extra: {
      'items': _cartItems,
      'package': _package,
      'plan': _editing ? _plan : 'B2C',
      if (_editing) 'quote': widget.editQuote,
    });
    if (saved == null || !mounted) return;
    if (_editing) {
      context.pop(saved);
      return;
    }
    setState(() {
      _qty.clear();
      _package = null;
    });
    context.push('/quotes/${saved['id']}');
  }

  Future<void> _checkout() async {
    if (_dash?['sales']?['access'] != true) {
      return toast(context, 'Buying unlocks after your account is active. You can still send quotes.', error: true);
    }
    final result = await showModalBottomSheet<Json>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (_) => _CheckoutSheet(
        plan: _plan,
        subtotal: _subtotal,
        mrpTotal: _mrp,
        bv: _bv,
        submit: (customer, payment) => Api.createOrder(
          plan: _plan,
          items: _qty.entries.where((e) => e.value > 0).map((e) => {'product_id': e.key, 'qty': e.value}).toList(),
          customer: customer,
          payment: payment,
          idempotencyKey: _orderKey,
        ),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _qty.clear();
      _package = null;
      _orderKey = const Uuid().v4();
    });
    await showDialog(
      context: context,
      builder: (_) => AlertDialog(
        icon: const Icon(Icons.check_circle_rounded, color: RA.green, size: 48),
        title: Text('Order ${result['order_no']} placed'),
        content: Text(
          'Total ${inr(result['total'])} · ${bv(result['total_bv'])} BV\n\n'
          '${result['status'] == 'confirmed' ? 'The order is confirmed and BV is added.' : 'BV is added as soon as the company confirms payment.'}',
          textAlign: TextAlign.center,
        ),
        actions: [
          TextButton(onPressed: () { Navigator.pop(context); context.push('/orders'); }, child: const Text('My orders')),
          FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(100, 44)), onPressed: () => Navigator.pop(context), child: const Text('Done')),
        ],
      ),
    );
    _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null && _dash == null) return SafeArea(child: ErrorView(message: friendlyError(_error!), onRetry: _load));
    if (_dash == null) return const Center(child: CircularProgressIndicator(color: RA.teal));
    final sales = Json.from(_dash!['sales']);
    final plans = List<String>.from(sales['plans']);
    final access = sales['access'] == true;
    final items = _qty.values.fold(0, (a, b) => a + b);

    return Scaffold(
      appBar: _editing ? AppBar(title: const Text('Edit quote')) : null,
      body: SafeArea(
        child: RefreshIndicator(
          color: RA.teal,
          onRefresh: _load,
          child: ListView(padding: const EdgeInsets.only(bottom: 110), children: [
            if (!_editing) const BrandBar(),
            PageTitle(_editing ? 'Edit ${widget.editQuote!['quote_no']}' : 'Sales',
                subtitle: _editing ? 'Change products, then update the quote.' : 'Buy, or send a quote to your client in a minute.', onRefresh: _load),
            if (!access && !_editing)
              SectionCard(
                color: RA.amberSoft,
                child: const Text('Buying unlocks after your account is active. You can already send quotes to clients.',
                    style: TextStyle(color: RA.amber, fontWeight: FontWeight.w600)),
              ),
            if (_packages.isNotEmpty)
              SectionCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const CardHeader(icon: Icons.bolt_rounded, title: 'Fast quote', subtitle: 'Tap a home size to fill the cart room by room.'),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 92,
                    child: ListView(scrollDirection: Axis.horizontal, children: [
                      for (final pk in _packages)
                        Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(18),
                            onTap: _products == null ? null : () => _applyPackage(pk),
                            child: Container(
                              width: 150,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(18),
                                gradient: _package == pk['key'] ? RA.navyGradient : null,
                                color: _package == pk['key'] ? null : RA.tealSoft,
                              ),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                                Text(pk['name'], style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17, color: _package == pk['key'] ? Colors.white : RA.navy)),
                                Text(pk['subtitle'] ?? '', style: TextStyle(fontSize: 12, color: _package == pk['key'] ? const Color(0xFFC9D6E3) : RA.muted)),
                                Text(inr(pk['mrp_total']), style: TextStyle(fontWeight: FontWeight.w700, color: _package == pk['key'] ? RA.tealBright : RA.teal)),
                              ]),
                            ),
                          ),
                        ),
                    ]),
                  ),
                ]),
              ),
            SectionCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const CardHeader(icon: Icons.add_shopping_cart_rounded, title: 'Products', subtitle: 'Pick products, then tap Quote for a client or Buy.'),
                const SizedBox(height: 10),
                KV('Eligible sale plan', '${sales['next_plan']} Plan', valueColor: RA.teal),
                if (plans.length > 1 && !_editing) ...[
                  const SizedBox(height: 6),
                  Row(children: [
                    for (final p in plans) ...[
                      ChoiceChip(label: Text('$p Plan'), selected: _plan == p, onSelected: (_) => _switchPlan(p)),
                      const SizedBox(width: 8),
                    ],
                  ]),
                ],
                const SizedBox(height: 14),
                Text('Choose Products', style: heading.copyWith(fontSize: 21)),
                const SizedBox(height: 10),
                if (_products == null)
                  const Padding(padding: EdgeInsets.all(16), child: Text('Loading eligible products…', style: TextStyle(color: RA.muted, fontSize: 16)))
                else if (_products!.isEmpty)
                  const EmptyView(Icons.inventory_2_outlined, 'No products available for this plan.')
                else
                  for (final p in _products!) _ProductRow(
                    p: p,
                    qty: _qty[p['id']] ?? 0,
                    enabled: true,
                    onChanged: (n) => setState(() => n <= 0 ? _qty.remove(p['id']) : _qty[p['id'] as int] = n),
                  ),
                const SizedBox(height: 8),
                const Text('If a request times out, retry with the same details. Your order reference remains protected.',
                    style: TextStyle(color: RA.muted, fontSize: 13.5)),
              ]),
            ),
            SectionCard(
              child: Column(children: [
                const CardHeader(icon: Icons.assignment_ind_rounded, title: 'Sales Eligibility', subtitle: 'Your current eligibility and benefits.'),
                const SizedBox(height: 8),
                KV('Next eligible sale', '${sales['next_plan']} Plan'),
                KV('Sales access', access ? 'Active' : 'Inactive'),
                KV('B2B self discount (DP)', '${bv(sales['self_discount'])}% off MRP'),
                if (plans.contains('B2C')) ...[
                  KV('B2C retail margin', '${bv(sales['retail_margin'])}%'),
                  KV('B2C personal commission + demo', '${bv(sales['personal_commission'])}% + ${bv(sales['demo_expense'])}% of BV'),
                ],
              ]),
            ),
            SectionCard(
              color: RA.amberSoft,
              child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                CardHeader(icon: Icons.info_rounded, iconBg: Colors.white, title: 'Quick Tips', subtitle: 'For a smooth sale'),
                SizedBox(height: 12),
                Text('Only products eligible for this plan appear here.', style: TextStyle(fontSize: 15.5)),
                SizedBox(height: 8),
                Text('B2B: you buy at DP for your business. B2C: your customer pays MRP and you earn retail margin and commission.', style: TextStyle(fontSize: 15.5)),
                SizedBox(height: 8),
                Text('Your first purchase must be under the B2B Plan. B2C sales unlock after it is confirmed.', style: TextStyle(fontSize: 15.5)),
                SizedBox(height: 8),
                Text('Orders are linked to your consultant account automatically.', style: TextStyle(fontSize: 15.5)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: OutlinedButton.icon(onPressed: () => context.push('/orders'), icon: const Icon(Icons.receipt_long_rounded), label: const Text('My orders')),
            ),
          ]),
        ),
      ),
      bottomSheet: items == 0
          ? null
          : Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              decoration: const BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(color: Color(0x1A000000), blurRadius: 16)]),
              child: SafeArea(
                top: false,
                child: Row(children: [
                  Expanded(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('$items item${items > 1 ? 's' : ''} · ${bv(_bv)} BV', style: const TextStyle(color: RA.muted)),
                      Text(inr(_subtotal), style: heading.copyWith(fontSize: 22)),
                      Text('or ${rbp(_subtotal)}', style: const TextStyle(color: RA.teal, fontWeight: FontWeight.w600, fontSize: 12.5)),
                    ]),
                  ),
                  if (_editing)
                    SizedBox(width: 170, child: FilledButton(style: FilledButton.styleFrom(backgroundColor: RA.teal), onPressed: _quote, child: const Text('Update quote')))
                  else ...[
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48), padding: const EdgeInsets.symmetric(horizontal: 14)),
                      onPressed: _quote,
                      icon: const Icon(Icons.request_quote_outlined, color: RA.teal),
                      label: const Text('Quote', style: TextStyle(color: RA.teal)),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: RA.teal, minimumSize: const Size(96, 48)),
                      onPressed: _checkout,
                      child: const Text('Buy'),
                    ),
                  ],
                ]),
              ),
            ),
    );
  }
}

class _ProductRow extends StatelessWidget {
  final Json p;
  final int qty;
  final bool enabled;
  final ValueChanged<int> onChanged;
  const _ProductRow({required this.p, required this.qty, required this.enabled, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final selected = qty > 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: selected ? RA.teal : RA.line, width: selected ? 2 : 1.5),
      ),
      child: Row(children: [
        Checkbox(value: selected, onChanged: enabled ? (v) => onChanged(v == true ? 1 : 0) : null, activeColor: RA.teal),
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: CachedNetworkImage(
            imageUrl: Api.imageUrl(p['image_url']),
            width: 72,
            height: 72,
            fit: BoxFit.cover,
            errorWidget: (_, _, _) => Container(width: 72, height: 72, color: RA.tealSoft, child: const Icon(Icons.home_rounded, color: RA.teal)),
            placeholder: (_, _) => Container(width: 72, height: 72, color: RA.bg),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p['name'], style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
            Text('Product #${p['id']} · SKU ${p['sku']}', style: const TextStyle(color: RA.muted, fontSize: 12.5)),
            Text('${inr(p['price'])} incl. GST', style: const TextStyle(color: RA.teal, fontWeight: FontWeight.w700, fontSize: 15)),
            Text('or ${rbp(p['price'])}', style: const TextStyle(color: RA.navy, fontWeight: FontWeight.w600, fontSize: 13)),
            if (toD(p['mrp']) > toD(p['price'])) Text('MRP ${inr(p['mrp'])}', style: const TextStyle(color: RA.muted, fontSize: 12.5, decoration: TextDecoration.lineThrough)),
            Text('${bv(p['bv'])} BV', style: const TextStyle(color: RA.muted, fontSize: 12.5)),
            if (selected)
              Row(children: [
                _q(Icons.remove_rounded, () => onChanged(qty - 1)),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text('$qty', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
                _q(Icons.add_rounded, () => onChanged(qty + 1)),
              ]),
          ]),
        ),
      ]),
    );
  }

  Widget _q(IconData i, VoidCallback f) => InkWell(
        onTap: f,
        borderRadius: BorderRadius.circular(99),
        child: Container(
          margin: const EdgeInsets.only(top: 6),
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(border: Border.all(color: RA.line), shape: BoxShape.circle),
          child: Icon(i, size: 18, color: RA.navy),
        ),
      );
}

class _CheckoutSheet extends StatefulWidget {
  final String plan;
  final double subtotal;
  final double mrpTotal;
  final double bv;
  final Future<Json> Function(Json customer, Json payment) submit;
  const _CheckoutSheet({required this.plan, required this.subtotal, required this.mrpTotal, required this.bv, required this.submit});

  @override
  State<_CheckoutSheet> createState() => _CheckoutSheetState();
}

class _CheckoutSheetState extends State<_CheckoutSheet> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  final _gstin = TextEditingController();
  final _ref = TextEditingController();
  String _mode = 'UPI';
  bool _busy = false;
  double? _points;

  @override
  void initState() {
    super.initState();
    Api.myPoints().then((c) {
      if (!mounted) return;
      final bal = toD(c['balance']);
      setState(() {
        _points = bal;
        if (bal >= widget.subtotal && bal > 0) _mode = 'RB Points';
      });
    }).catchError((_) {});
  }

  bool get _payByPoints => _mode == 'RB Points';

  Future<void> _place() async {
    if (!_form.currentState!.validate()) return;
    if (_payByPoints && (_points ?? 0) < widget.subtotal) {
      toast(context, 'Not enough RB Points for this order', error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      final r = await widget.submit(
        {'name': _name.text.trim(), 'phone': _phone.text.trim(), 'address': _address.text.trim(), if (_gstin.text.trim().isNotEmpty) 'gstin': _gstin.text.trim().toUpperCase()},
        {'mode': _mode, 'ref': _payByPoints ? '' : _ref.text.trim()},
      );
      if (mounted) Navigator.pop(context, r);
    } catch (e) {
      if (mounted) toast(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final discount = widget.mrpTotal - widget.subtotal;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: Form(
          key: _form,
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(22), children: [
            Center(child: Container(width: 42, height: 4, decoration: BoxDecoration(color: RA.line, borderRadius: BorderRadius.circular(9)))),
            const SizedBox(height: 14),
            Text('Customer details', style: heading.copyWith(fontSize: 21)),
            const SizedBox(height: 14),
            TextFormField(controller: _name, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Customer name'),
                validator: (v) => (v ?? '').trim().length >= 2 ? null : 'Required'),
            const SizedBox(height: 12),
            TextFormField(controller: _phone, keyboardType: TextInputType.phone, maxLength: 10, decoration: const InputDecoration(labelText: 'Customer mobile', counterText: ''),
                validator: (v) => RegExp(r'^[6-9]\d{9}$').hasMatch((v ?? '').trim()) ? null : '10 digit mobile number'),
            const SizedBox(height: 12),
            TextFormField(controller: _address, maxLines: 2, decoration: const InputDecoration(labelText: 'Installation address')),
            if (widget.plan == 'B2B') ...[
              const SizedBox(height: 12),
              TextFormField(controller: _gstin, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Business GSTIN (optional)')),
            ],
            const SizedBox(height: 16),
            const Text('Payment', style: TextStyle(fontWeight: FontWeight.w600, color: RA.navy)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 4, children: [
              if ((_points ?? 0) > 0)
                ChoiceChip(
                  avatar: const Icon(Icons.toll_rounded, size: 18, color: RA.teal),
                  label: Text('RB Points (${bv(_points)})'),
                  selected: _payByPoints,
                  onSelected: (_) => setState(() => _mode = 'RB Points'),
                ),
              for (final m in const ['UPI', 'Bank transfer', 'Cash', 'Card'])
                ChoiceChip(label: Text(m), selected: _mode == m, onSelected: (_) => setState(() => _mode = m)),
            ]),
            const SizedBox(height: 12),
            if (_payByPoints)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: (_points ?? 0) >= widget.subtotal ? RA.tealSoft : RA.redSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  (_points ?? 0) >= widget.subtotal
                      ? '${bv(widget.subtotal)} RB Points will be used. Balance after this order: ${bv((_points ?? 0) - widget.subtotal)}. The order is confirmed instantly.'
                      : 'You need ${bv(widget.subtotal - (_points ?? 0))} more RB Points. Pay the company and ask for a top-up, or choose another payment mode.',
                  style: const TextStyle(fontSize: 13.5),
                ),
              )
            else
              TextFormField(controller: _ref, decoration: const InputDecoration(labelText: 'Payment reference / UTR (optional)')),
            const SizedBox(height: 18),
            KV('MRP value', inr(widget.mrpTotal), bold: false),
            if (discount > 0) KV('Self discount (DP)', '− ${inr(discount)}', valueColor: RA.green),
            KV(widget.plan == 'B2B' ? 'You pay (DP, incl. GST)' : 'Customer pays (MRP, incl. GST)', inr(widget.subtotal)),
            KV('In RB Points', rbp(widget.subtotal), bold: false),
            KV('Business volume', '${bv(widget.bv)} BV', valueColor: RA.teal),
            const SizedBox(height: 14),
            FilledButton(onPressed: _busy ? null : _place, child: Text(_busy ? 'Placing order…' : _payByPoints ? 'Pay ${bv(widget.subtotal)} RB Points & place order' : 'Place ${widget.plan} order')),
          ]),
        ),
      ),
    );
  }
}
