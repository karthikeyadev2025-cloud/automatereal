import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Client details for a quote. Pops with the saved quote ({id, quote_no, ...}).
class QuoteFormScreen extends StatefulWidget {
  final List<Json> items;
  final String? package;
  final String plan;
  final Json? quote; // editing an existing quote
  const QuoteFormScreen({super.key, required this.items, this.package, this.plan = 'B2C', this.quote});

  @override
  State<QuoteFormScreen> createState() => _QuoteFormScreenState();
}

class _QuoteFormScreenState extends State<QuoteFormScreen> {
  final _form = GlobalKey<FormState>();
  late final Json q = widget.quote ?? const {};
  late final _name = TextEditingController(text: q['client_name']);
  late final _phone = TextEditingController(text: q['client_phone']);
  late final _email = TextEditingController(text: q['client_email']);
  late final _billing = TextEditingController(text: q['billing_address']);
  late final _site = TextEditingController(text: q['site_address']);
  late final _city = TextEditingController(text: q['city'] ?? '');
  late final _state = TextEditingController(text: q['state'] ?? 'Telangana');
  late final _pin = TextEditingController(text: q['pincode']);
  late final _gstin = TextEditingController(text: q['client_gstin']);
  late final _notes = TextEditingController(text: q['notes']);
  late bool _sameSite = (q['site_address'] ?? '').toString().isEmpty;
  bool _busy = false;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final saved = await Api.saveQuote(
        id: q['id'],
        plan: widget.plan,
        items: widget.items,
        package: widget.package,
        notes: _notes.text,
        client: {
          'name': _name.text,
          'phone': _phone.text,
          'email': _email.text,
          'billing_address': _billing.text,
          'site_address': _sameSite ? '' : _site.text,
          'city': _city.text,
          'state': _state.text,
          'pincode': _pin.text,
          'gstin': _gstin.text,
        },
      );
      if (mounted) context.pop(saved);
    } catch (e) {
      if (mounted) toast(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.items.fold<int>(0, (a, b) => a + (b['qty'] as int));
    return Scaffold(
      appBar: AppBar(title: Text(q['id'] == null ? 'Client details' : 'Update ${q['quote_no']}')),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.fromLTRB(20, 12, 20, 32), children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: RA.tealSoft, borderRadius: BorderRadius.circular(14)),
              child: Text('$count item${count == 1 ? '' : 's'} in this quote${widget.package != null ? ' · ${widget.package!.toUpperCase()} package' : ''}. '
                  'The quote is emailed to DVE Automation and you can send it to the client on WhatsApp.',
                  style: const TextStyle(color: RA.navy, fontSize: 13.5)),
            ),
            const SizedBox(height: 18),
            TextFormField(controller: _name, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Client name'),
                validator: (v) => (v ?? '').trim().length >= 2 ? null : 'Required'),
            const SizedBox(height: 12),
            TextFormField(controller: _phone, keyboardType: TextInputType.phone, maxLength: 10,
                decoration: const InputDecoration(labelText: 'Client mobile (WhatsApp)', prefixText: '+91 ', counterText: ''),
                validator: (v) => RegExp(r'^\d{10}$').hasMatch((v ?? '').replaceAll(RegExp(r'\D'), '')) ? null : 'Enter a 10 digit mobile number'),
            const SizedBox(height: 12),
            TextFormField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Client email (optional)'),
                validator: (v) => (v ?? '').trim().isEmpty || (v!.contains('@') && v.contains('.')) ? null : 'Enter a valid email'),
            const SizedBox(height: 12),
            TextFormField(controller: _billing, maxLines: 2, textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Billing address'),
                validator: (v) => (v ?? '').trim().length >= 5 ? null : 'Required for the invoice'),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: TextFormField(controller: _city, decoration: const InputDecoration(labelText: 'City'),
                  validator: (v) => (v ?? '').trim().isNotEmpty ? null : 'Required')),
              const SizedBox(width: 12),
              Expanded(child: TextFormField(controller: _pin, keyboardType: TextInputType.number, maxLength: 6,
                  decoration: const InputDecoration(labelText: 'PIN code', counterText: ''))),
            ]),
            const SizedBox(height: 12),
            TextFormField(controller: _state, decoration: const InputDecoration(labelText: 'State', helperText: 'Decides CGST + SGST or IGST on the invoice'),
                validator: (v) => (v ?? '').trim().isNotEmpty ? null : 'Required'),
            const SizedBox(height: 6),
            CheckboxListTile(
              value: _sameSite,
              onChanged: (v) => setState(() => _sameSite = v ?? true),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('Installation site is the same as billing address'),
            ),
            if (!_sameSite) ...[
              TextFormField(controller: _site, maxLines: 2, textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Site / delivery address'),
                  validator: (v) => _sameSite || (v ?? '').trim().length >= 5 ? null : 'Required'),
              const SizedBox(height: 12),
            ],
            TextFormField(controller: _gstin, textCapitalization: TextCapitalization.characters, maxLength: 15,
                decoration: const InputDecoration(labelText: 'Client GSTIN (optional)', counterText: ''),
                validator: (v) => (v ?? '').trim().isEmpty || (v!.trim().length == 15) ? null : 'GSTIN has 15 characters'),
            const SizedBox(height: 12),
            TextFormField(controller: _notes, maxLines: 2, decoration: const InputDecoration(labelText: 'Notes for yourself (not shown to client)')),
            const SizedBox(height: 22),
            FilledButton.icon(
              onPressed: _busy ? null : _save,
              icon: const Icon(Icons.check_rounded),
              label: Text(_busy ? 'Saving…' : q['id'] == null ? 'Create quote' : 'Update quote'),
            ),
          ]),
        ),
      ),
    );
  }
}
