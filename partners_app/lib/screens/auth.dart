import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/bank.dart';
import '../widgets/ui.dart';
import 'settings.dart' show LanguageThemeRow;

enum _Mode { login, register, reset }

/// Sign in · create an account (name, phone, password → code) · reset.
class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});
  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  _Mode _mode = _Mode.login;
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _pass = TextEditingController();
  final _acct = TextEditingController();
  String? _bank;
  bool _busy = false;
  bool _show = false;
  String? _error;

  // code step
  String? _challenge;
  final _code = TextEditingController();
  final _newPass = TextEditingController();
  int _resendIn = 0;
  Timer? _timer;
  final _idem = 'reg-${DateTime.now().microsecondsSinceEpoch}-${math.Random().nextInt(1 << 30)}';

  @override
  void initState() {
    super.initState();
    final m = ref.read(sessionProvider).message;
    if (m != null) _error = m;
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final c in [_name, _phone, _pass, _acct, _code, _newPass]) {
      c.dispose();
    }
    super.dispose();
  }

  String get _phoneVal {
    var v = _phone.text.replaceAll(RegExp(r'[\s\-()]'), '');
    if (v.startsWith('00')) v = '+${v.substring(2)}';
    return v;
  }

  void _countdown(dynamic after) {
    _timer?.cancel();
    _resendIn = (num0(after)).round().clamp(0, 600);
    if (_resendIn == 0) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _resendIn = math.max(0, _resendIn - 1));
      if (_resendIn == 0) t.cancel();
    });
  }

  Future<void> _run(Future<void> Function() work) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work();
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    final lang = ref.read(localeProvider);
    final api = ref.read(apiProvider);
    if (_challenge != null) {
      if (_code.text.trim().length < 4 || (_mode == _Mode.reset && _newPass.text.length < 8)) {
        setState(() => _error = ref.tr('fillAll'));
        return;
      }
      return _run(() async {
        final path = _mode == _Mode.register ? '/partners/auth/register/verify' : '/partners/auth/password/verify';
        final t = await api.post(path, {
          'challenge_id': _challenge,
          'code': _code.text.trim(),
          if (_mode == _Mode.reset) 'new_password': _newPass.text,
        });
        await ref.read(sessionProvider.notifier).signedIn(map(t));
      });
    }
    if (_phoneVal.length < 8 ||
        (_mode != _Mode.reset && _pass.text.isEmpty) ||
        (_mode == _Mode.register && (_name.text.trim().length < 2 || _pass.text.length < 8))) {
      setState(() => _error = ref.tr(_mode == _Mode.register && _pass.text.isNotEmpty && _pass.text.length < 8 ? 'passwordHint' : 'fillAll'));
      return;
    }
    if (_mode == _Mode.register && (_bank == null || _acct.text.trim().length < 3)) {
      setState(() => _error = ref.tr(_bank == null ? 'chooseBank' : 'accountNoNeeded'));
      return;
    }
    await _run(() async {
      switch (_mode) {
        case _Mode.login:
          final t = await api.post('/partners/auth/login', {'phone': _phoneVal, 'password': _pass.text});
          await ref.read(sessionProvider.notifier).signedIn(map(t));
        case _Mode.register:
          final r = map(await api.post('/partners/auth/register/start', {
            'full_name': _name.text.trim(),
            'phone': _phoneVal,
            'password': _pass.text,
            'locale': lang,
            'idempotency_key': _idem,
            'payout_method': _bank,
            'account_no': _acct.text.replaceAll(RegExp(r'\s'), ''),
            'holder_name': _name.text.trim(),
          }));
          setState(() => _challenge = str(r['challenge_id']));
          _countdown(r['resend_after']);
        case _Mode.reset:
          final r = map(await api.post('/partners/auth/password/start', {'phone': _phoneVal, 'locale': lang}));
          setState(() => _challenge = str(r['challenge_id']));
          _countdown(r['resend_after']);
      }
    });
  }

  Future<void> _resend() => _run(() async {
        final r = map(await ref.read(apiProvider).post('/partners/auth/otp/resend', {'challenge_id': _challenge, 'channel': 'sms'}));
        _countdown(r['resend_after']);
        if (mounted) toast(context, ref.tr('verifySent'));
      });

  void _switch(_Mode m) => setState(() {
        _mode = m;
        _challenge = null;
        _error = null;
        _code.clear();
      });

  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    final codeStep = _challenge != null;
    final title = codeStep
        ? ref.tr(_mode == _Mode.reset ? 'resetTitle' : 'verifyTitle')
        : ref.tr(switch (_mode) { _Mode.login => 'login', _Mode.register => 'register', _Mode.reset => 'resetTitle' });
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(22, 12, 22, 28),
          children: [
            const LanguageThemeRow(compact: true),
            const SizedBox(height: 8),
            Center(
              child: SizedBox(width: 128, height: 128, child: FrameLessLogo(size: 128, dark: p.dark)),
            ),
            const SizedBox(height: 14),
            Text(ref.tr('welcome'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text(ref.tr('welcomeHint'), textAlign: TextAlign.center, style: TextStyle(color: p.text2, height: 1.5)),
            const SizedBox(height: 22),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 320),
              transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0, .04), end: Offset.zero).animate(a), child: c)),
              child: Box(
                key: ValueKey('$_mode$codeStep'),
                padding: const EdgeInsets.all(18),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 14),
                  if (!codeStep) ...[
                    if (_mode == _Mode.register) ...[
                      TextField(controller: _name, textInputAction: TextInputAction.next, textCapitalization: TextCapitalization.words,
                          decoration: InputDecoration(labelText: ref.tr('fullName'), prefixIcon: const Icon(Icons.person_outline))),
                      const SizedBox(height: 12),
                    ],
                    TextField(
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      textDirection: TextDirection.ltr,
                      textInputAction: _mode == _Mode.reset ? TextInputAction.done : TextInputAction.next,
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+\s\-()]'))],
                      decoration: InputDecoration(labelText: ref.tr('phone'), helperText: ref.tr('phoneHint'), prefixIcon: const Icon(Icons.phone_iphone)),
                    ),
                    if (_mode != _Mode.reset) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: _pass,
                        obscureText: !_show,
                        onSubmitted: (_) => _submit(),
                        decoration: InputDecoration(
                          labelText: ref.tr('password'),
                          helperText: _mode == _Mode.register ? ref.tr('passwordHint') : null,
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(icon: Icon(_show ? Icons.visibility_off : Icons.visibility), onPressed: () => setState(() => _show = !_show)),
                        ),
                      ),
                    ],
                    if (_mode == _Mode.register) ...[
                      const SizedBox(height: 16),
                      Text(ref.tr('receiveBank'), style: const TextStyle(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text(ref.tr('receiveBankHint'), style: TextStyle(color: p.text3, fontSize: 11.5)),
                      const SizedBox(height: 10),
                      BankChoice(value: _bank, ar: ref.read(localeProvider) != 'en', onChanged: (b) => setState(() => _bank = b)),
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('account-no'),
                        controller: _acct,
                        keyboardType: TextInputType.number,
                        textDirection: TextDirection.ltr,
                        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9A-Za-z\-]'))],
                        decoration: InputDecoration(
                          labelText: _bank == null ? ref.tr('accountNo') : '${ref.tr('accountNo')} — ${bankName(_bank!, ref.read(localeProvider) != 'en')}',
                          prefixIcon: const Icon(Icons.account_balance_outlined),
                        ),
                      ),
                    ],
                  ] else ...[
                    Text(ref.tr('verifySent'), style: TextStyle(color: p.text2)),
                    Text(_phoneVal, textDirection: TextDirection.ltr, textAlign: TextAlign.start, style: const TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _code,
                      autofocus: true,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      maxLength: 8,
                      autofillHints: const [AutofillHints.oneTimeCode],
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      style: const TextStyle(fontSize: 24, letterSpacing: 10, fontWeight: FontWeight.w900),
                      decoration: InputDecoration(counterText: '', labelText: ref.tr('code')),
                    ),
                    if (_mode == _Mode.reset) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: _newPass,
                        obscureText: !_show,
                        decoration: InputDecoration(
                          labelText: ref.tr('newPassword'),
                          helperText: ref.tr('passwordHint'),
                          prefixIcon: const Icon(Icons.lock_reset),
                          suffixIcon: IconButton(icon: Icon(_show ? Icons.visibility_off : Icons.visibility), onPressed: () => setState(() => _show = !_show)),
                        ),
                      ),
                    ],
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton(
                        onPressed: _resendIn > 0 || _busy ? null : _resend,
                        child: Text(_resendIn > 0 ? ref.tr('resendIn', {'s': '$_resendIn'}) : ref.tr('resend')),
                      ),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: Fy.danger.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
                      child: Row(children: [
                        const Ic(HugeIcons.strokeRoundedAlert02, size: 18, color: Fy.danger),
                        const SizedBox(width: 8),
                        Expanded(child: Text(_error!, style: const TextStyle(color: Fy.danger, fontWeight: FontWeight.w700, fontSize: 13))),
                      ]),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Btn(codeStep ? ref.tr('confirm') : (_mode == _Mode.login ? ref.tr('login') : ref.tr('continue')),
                      busy: _busy, onPressed: _submit),
                ]),
              ),
            ),
            const SizedBox(height: 12),
            if (_mode == _Mode.login) ...[
              TextButton(onPressed: () => _switch(_Mode.reset), child: Text(ref.tr('forgot'))),
              Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(ref.tr('noAccount'), style: TextStyle(color: p.text2)),
                TextButton(onPressed: () => _switch(_Mode.register), child: Text(ref.tr('register'), style: const TextStyle(fontWeight: FontWeight.w800))),
              ]),
            ] else
              Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(ref.tr('haveAccount'), style: TextStyle(color: p.text2)),
                TextButton(onPressed: () => _switch(_Mode.login), child: Text(ref.tr('login'), style: const TextStyle(fontWeight: FontWeight.w800))),
              ]),
          ],
        ),
      ),
    );
  }
}
