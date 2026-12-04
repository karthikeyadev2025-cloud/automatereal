import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../theme.dart';
import '../widgets/common.dart';

class KycScreen extends StatefulWidget {
  const KycScreen({super.key});
  @override
  State<KycScreen> createState() => _KycScreenState();
}

class _KycScreenState extends State<KycScreen> {
  final _form = GlobalKey<FormState>();
  final _c = {
    for (final k in ['pan_number', 'aadhaar_last4', 'account_holder', 'bank_name', 'account_number', 'ifsc', 'upi_id', 'address', 'pincode', 'nominee_name', 'nominee_relation'])
      k: TextEditingController(),
  };
  final Map<String, String?> _docs = {'pan_doc_path': null, 'aadhaar_doc_path': null, 'bank_doc_path': null};
  String _status = 'not_submitted';
  String? _note;
  bool _loading = true;
  bool _busy = false;
  final _confirmAcc = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await Api.dashboard();
      final k = await Api.kyc();
      _status = d['consultant']['kyc_status'];
      if (k != null) {
        for (final e in _c.entries) {
          e.value.text = (k[e.key] ?? '').toString();
        }
        _confirmAcc.text = _c['account_number']!.text;
        for (final key in _docs.keys) {
          _docs[key] = k[key];
        }
        _note = k['rejection_note'];
      }
    } catch (e) {
      if (mounted) toast(context, friendlyError(e), error: true);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _pick(String key, String name) async {
    final src = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (_) => SafeArea(
        child: Wrap(children: [
          ListTile(leading: const Icon(Icons.photo_camera_rounded), title: const Text('Take photo'), onTap: () => Navigator.pop(context, ImageSource.camera)),
          ListTile(leading: const Icon(Icons.photo_library_rounded), title: const Text('Choose from gallery'), onTap: () => Navigator.pop(context, ImageSource.gallery)),
        ]),
      ),
    );
    if (src == null) return;
    final f = await ImagePicker().pickImage(source: src, maxWidth: 1800, imageQuality: 80);
    if (f == null) return;
    setState(() => _busy = true);
    try {
      final bytes = await f.readAsBytes();
      final ext = f.name.split('.').last.toLowerCase();
      final path = await Api.uploadKycDoc(name, bytes, ext.length > 4 ? 'jpg' : ext);
      setState(() => _docs[key] = path);
      if (mounted) toast(context, 'Document uploaded');
    } catch (e) {
      if (mounted) toast(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    if (_docs['pan_doc_path'] == null || _docs['bank_doc_path'] == null) {
      return toast(context, 'Upload your PAN card and a cancelled cheque or passbook', error: true);
    }
    setState(() => _busy = true);
    try {
      await Api.submitKyc({
        for (final e in _c.entries) e.key: e.value.text.trim(),
        'pan_number': _c['pan_number']!.text.trim().toUpperCase(),
        'ifsc': _c['ifsc']!.text.trim().toUpperCase(),
        ..._docs,
      });
      if (!mounted) return;
      toast(context, 'KYC submitted for verification');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) toast(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _f(String key, String label, {TextInputType? type, String? Function(String)? check, int? max, TextCapitalization cap = TextCapitalization.none}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          controller: _c[key],
          keyboardType: type,
          maxLength: max,
          textCapitalization: cap,
          enabled: _status != 'verified',
          decoration: InputDecoration(labelText: label, counterText: ''),
          validator: check == null ? null : (v) => check((v ?? '').trim()),
        ),
      );

  Widget _doc(String key, String name, String label) {
    final done = _docs[key] != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: OutlinedButton.icon(
        onPressed: _busy || _status == 'verified' ? null : () => _pick(key, name),
        icon: Icon(done ? Icons.check_circle_rounded : Icons.upload_file_rounded, color: done ? RA.green : RA.teal),
        label: Text(done ? '$label uploaded · replace' : 'Upload $label'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: 'KYC & Payout Details',
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: RA.teal))
          : Form(
              key: _form,
              child: ListView(padding: const EdgeInsets.all(18), children: [
                Row(children: [const Text('Status: ', style: TextStyle(color: RA.muted)), StatusChip(_status)]),
                if (_status == 'rejected' && _note != null)
                  Container(
                    margin: const EdgeInsets.only(top: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: RA.redSoft, borderRadius: BorderRadius.circular(12)),
                    child: Text(_note!, style: const TextStyle(color: RA.red)),
                  ),
                if (_status == 'verified')
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text('Your KYC is verified. To change bank details, contact support.', style: TextStyle(color: RA.muted)),
                  ),
                const SizedBox(height: 18),
                Text('Identity', style: heading.copyWith(fontSize: 18)),
                const SizedBox(height: 10),
                _f('pan_number', 'PAN', max: 10, cap: TextCapitalization.characters,
                    check: (v) => RegExp(r'^[A-Za-z]{5}\d{4}[A-Za-z]$').hasMatch(v) ? null : 'Enter a valid PAN'),
                _f('aadhaar_last4', 'Last 4 digits of Aadhaar', type: TextInputType.number, max: 4,
                    check: (v) => v.isEmpty || RegExp(r'^\d{4}$').hasMatch(v) ? null : '4 digits'),
                _f('address', 'Address', check: (v) => v.length > 5 ? null : 'Required'),
                _f('pincode', 'PIN code', type: TextInputType.number, max: 6, check: (v) => RegExp(r'^\d{6}$').hasMatch(v) ? null : '6 digits'),
                const SizedBox(height: 8),
                Text('Bank account for payouts', style: heading.copyWith(fontSize: 18)),
                const SizedBox(height: 10),
                _f('account_holder', 'Account holder name', cap: TextCapitalization.words, check: (v) => v.length > 2 ? null : 'Required'),
                _f('bank_name', 'Bank name', cap: TextCapitalization.words, check: (v) => v.length > 2 ? null : 'Required'),
                _f('account_number', 'Account number', type: TextInputType.number, check: (v) => RegExp(r'^\d{9,18}$').hasMatch(v) ? null : '9 to 18 digits'),
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: TextFormField(
                    controller: _confirmAcc,
                    enabled: _status != 'verified',
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Confirm account number'),
                    validator: (v) => v?.trim() == _c['account_number']!.text.trim() ? null : 'Account numbers do not match',
                  ),
                ),
                _f('ifsc', 'IFSC', max: 11, cap: TextCapitalization.characters,
                    check: (v) => RegExp(r'^[A-Za-z]{4}0[A-Za-z0-9]{6}$').hasMatch(v) ? null : 'Enter a valid IFSC'),
                _f('upi_id', 'UPI ID (optional)'),
                const SizedBox(height: 8),
                Text('Nominee', style: heading.copyWith(fontSize: 18)),
                const SizedBox(height: 10),
                _f('nominee_name', 'Nominee name', cap: TextCapitalization.words),
                _f('nominee_relation', 'Relation'),
                const SizedBox(height: 8),
                Text('Documents', style: heading.copyWith(fontSize: 18)),
                const SizedBox(height: 10),
                _doc('pan_doc_path', 'pan', 'PAN card'),
                _doc('aadhaar_doc_path', 'aadhaar', 'Aadhaar (masked)'),
                _doc('bank_doc_path', 'bank', 'Cancelled cheque / passbook'),
                const SizedBox(height: 4),
                const Text('Documents are stored privately and used only for verification and TDS.', style: TextStyle(color: RA.muted, fontSize: 12.5)),
                const SizedBox(height: 18),
                if (_status != 'verified')
                  FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Please wait…' : (_status == 'submitted' ? 'Update and resubmit' : 'Submit for verification'))),
              ]),
            ),
    );
  }
}
