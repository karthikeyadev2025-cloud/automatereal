import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../api.dart';
import '../../config.dart';
import '../../push.dart';
import '../../theme.dart';
import '../../widgets/common.dart';

class RegisterScreen extends StatefulWidget {
  final String? sponsor;
  const RegisterScreen({super.key, this.sponsor});
  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _form = GlobalKey<FormState>();
  late final _sponsor = TextEditingController(text: widget.sponsor ?? '');
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _city = TextEditingController();
  final _state = TextEditingController(text: 'Telangana');
  final _password = TextEditingController();
  String _leg = '';
  String? _sponsorName;
  bool _sponsorOk = false;
  bool _agree = false;
  bool _busy = false;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    if (_sponsor.text.isNotEmpty) _check(_sponsor.text);
  }

  void _check(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () async {
      if (v.trim().length < 6) return setState(() { _sponsorName = null; _sponsorOk = false; });
      try {
        final r = await Api.checkSponsor(v);
        if (!mounted) return;
        setState(() {
          _sponsorOk = r['ok'] == true;
          _sponsorName = _sponsorOk ? 'Sponsor: ${r['name']}' : 'No active consultant with this ID';
        });
      } catch (_) {}
    });
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    if (!_sponsorOk) return toast(context, 'Enter a valid sponsor ID', error: true);
    if (!_agree) return toast(context, 'Please accept the terms to continue', error: true);
    setState(() => _busy = true);
    try {
      await Api.register(
        fullName: _name.text,
        phone: _phone.text,
        email: _email.text,
        password: _password.text,
        sponsorCode: _sponsor.text,
        leg: _leg,
        city: _city.text,
        state: _state.text,
      );
      if (!mounted) return;
      if (Api.isSignedIn) {
        Push.register();
      } else {
        await showDialog(
          context: context,
          builder: (_) => AlertDialog(
            title: const Text('Verify your email'),
            content: Text('We sent a confirmation link to ${_email.text.trim()}. Open it, then sign in.'),
            actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
          ),
        );
        if (mounted) context.go('/login');
      }
    } catch (e) {
      var msg = friendlyError(e);
      if (msg.toLowerCase().contains('database error')) msg = 'Could not register. This mobile number may already be registered.';
      if (mounted) toast(context, msg, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Join Real Automation'), leading: BackButton(onPressed: () => context.go('/login'))),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(20), children: [
            TextFormField(
              controller: _sponsor,
              textCapitalization: TextCapitalization.characters,
              onChanged: _check,
              decoration: InputDecoration(
                labelText: 'Sponsor consultant ID',
                prefixIcon: const Icon(Icons.badge_outlined),
                helperText: _sponsorName,
                helperStyle: TextStyle(color: _sponsorOk ? RA.green : RA.red, fontWeight: FontWeight.w600),
              ),
              validator: (v) => (v ?? '').trim().length >= 6 ? null : 'Required',
            ),
            const SizedBox(height: 14),
            const Text('Placement', style: TextStyle(fontWeight: FontWeight.w600, color: RA.navy)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              for (final o in const [('', 'Sponsor decides'), ('A', 'Team A'), ('B', 'Team B')])
                ChoiceChip(label: Text(o.$2), selected: _leg == o.$1, onSelected: (_) => setState(() => _leg = o.$1)),
            ]),
            const SizedBox(height: 18),
            TextFormField(controller: _name, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Full name (as on PAN)'),
                validator: (v) => (v ?? '').trim().length >= 3 ? null : 'Required'),
            const SizedBox(height: 14),
            TextFormField(controller: _phone, keyboardType: TextInputType.phone, maxLength: 10, decoration: const InputDecoration(labelText: 'Mobile number', prefixText: '+91 ', counterText: ''),
                validator: (v) => RegExp(r'^[6-9]\d{9}$').hasMatch((v ?? '').trim()) ? null : 'Enter a 10 digit mobile number'),
            const SizedBox(height: 14),
            TextFormField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email (used to sign in)'),
                validator: (v) => (v ?? '').contains('@') ? null : 'Enter a valid email'),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(child: TextFormField(controller: _city, decoration: const InputDecoration(labelText: 'City'))),
              const SizedBox(width: 12),
              Expanded(child: TextFormField(controller: _state, decoration: const InputDecoration(labelText: 'State'))),
            ]),
            const SizedBox(height: 14),
            TextFormField(controller: _password, obscureText: true, decoration: const InputDecoration(labelText: 'Create password'),
                validator: (v) => (v ?? '').length >= 8 ? null : 'At least 8 characters'),
            const SizedBox(height: 10),
            CheckboxListTile(
              value: _agree,
              onChanged: (v) => setState(() => _agree = v ?? false),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text.rich(TextSpan(text: 'I agree to the consultant terms and ', style: const TextStyle(fontSize: 13.5), children: [
                WidgetSpan(
                  child: GestureDetector(
                    onTap: () => launchUrl(Uri.parse(AppConfig.privacyUrl)),
                    child: const Text('privacy policy', style: TextStyle(fontSize: 13.5, color: RA.teal, fontWeight: FontWeight.w600)),
                  ),
                ),
              ])),
            ),
            const SizedBox(height: 8),
            FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Creating account...' : 'Create account')),
            const SizedBox(height: 12),
            const Text('Your account becomes active once your KYC is verified.', textAlign: TextAlign.center, style: TextStyle(color: RA.muted, fontSize: 12.5)),
          ]),
        ),
      ),
    );
  }
}
