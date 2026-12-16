import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../api.dart';
import '../../config.dart';
import '../../push.dart';
import '../../theme.dart';
import '../../widgets/common.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _mobile = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _hide = true;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await Api.signIn(_mobile.text, _password.text);
      Push.register();
    } catch (e) {
      if (mounted) toast(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _forgot() async {
    final m = _mobile.text.replaceAll(RegExp(r'\D'), '');
    final text = 'Hi, please reset my Real Automation app password.${m.length >= 10 ? ' My registered mobile number is $m.' : ''}';
    await launchUrl(Uri.parse('https://wa.me/${AppConfig.supportPhone.replaceAll('+', '')}?text=${Uri.encodeComponent(text)}'),
        mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: RA.navyDeep,
      body: Container(
        decoration: const BoxDecoration(gradient: RA.navyGradient),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Form(
                key: _form,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Center(child: Image.asset('assets/images/logo-dark.png', height: 72)),
                  const SizedBox(height: 10),
                  const Text('Consultant', textAlign: TextAlign.center,
                      style: TextStyle(color: RA.tealBright, letterSpacing: 6, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 36),
                  Container(
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(26)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text('Welcome back', style: heading.copyWith(fontSize: 24)),
                      const SizedBox(height: 4),
                      const Text('Sign in with your registered mobile number.', style: TextStyle(color: RA.muted)),
                      const SizedBox(height: 22),
                      TextFormField(
                        controller: _mobile,
                        keyboardType: TextInputType.phone,
                        maxLength: 10,
                        autofillHints: const [AutofillHints.telephoneNumberNational],
                        decoration: const InputDecoration(labelText: 'Mobile number', prefixText: '+91 ', prefixIcon: Icon(Icons.phone_android_rounded), counterText: ''),
                        validator: (v) => RegExp(r'^\d{10}$').hasMatch((v ?? '').trim()) ? null : 'Enter your 10 digit mobile number',
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _password,
                        obscureText: _hide,
                        autofillHints: const [AutofillHints.password],
                        onFieldSubmitted: (_) => _submit(),
                        decoration: InputDecoration(
                          labelText: 'Password',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined), onPressed: () => setState(() => _hide = !_hide)),
                        ),
                        validator: (v) => (v ?? '').isNotEmpty ? null : 'Enter your password',
                      ),
                      Align(alignment: Alignment.centerRight, child: TextButton(onPressed: _forgot, child: const Text('Forgot password?'))),
                      const SizedBox(height: 6),
                      FilledButton(
                        onPressed: _busy ? null : _submit,
                        child: _busy ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)) : const Text('Sign in'),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 20),
                  TextButton(
                    onPressed: () => context.go('/register'),
                    child: const Text.rich(TextSpan(text: 'New consultant? ', style: TextStyle(color: Color(0xFFC9D6E3)), children: [
                      TextSpan(text: 'Create your profile', style: TextStyle(color: RA.tealBright, fontWeight: FontWeight.w600)),
                    ])),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
