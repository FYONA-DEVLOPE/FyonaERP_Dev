import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/di/providers.dart' show apiClientProvider;
import '../../../../core/localization/app_localizations.dart';
import '../../../../core/responsive/r_api.dart';
import '../../../../core/theme/app_radius.dart';

/// FYONA Partners (owner 16-12): the optional «كود المسوق» a customer may
/// type before paying. One value for every way of paying (bank receipt,
/// card, Apple, computer); the server checks it again with each request.
final partnerCodeProvider = StateProvider<String>((ref) => '');

/// The code to send with a payment, or null when none was typed.
String? partnerCodeOf(WidgetRef ref) {
  final c = ref.read(partnerCodeProvider).trim().toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
  return c.isEmpty ? null : c;
}

enum _Check { idle, checking, valid, invalid, offline }

class PartnerCodeField extends ConsumerStatefulWidget {
  /// [glass]: the computer edition's dark glass screens.
  const PartnerCodeField({super.key, this.glass = false});

  final bool glass;

  @override
  ConsumerState<PartnerCodeField> createState() => _PartnerCodeFieldState();
}

class _PartnerCodeFieldState extends ConsumerState<PartnerCodeField> {
  late final TextEditingController _c = TextEditingController(text: ref.read(partnerCodeProvider));
  _Check _state = _Check.idle;
  String? _error;
  Timer? _debounce;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    if (_c.text.isNotEmpty) _schedule(_c.text, now: true);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _c.dispose();
    super.dispose();
  }

  void _schedule(String v, {bool now = false}) {
    ref.read(partnerCodeProvider.notifier).state = v;
    _debounce?.cancel();
    final code = v.trim().toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
    if (code.isEmpty) {
      setState(() {
        _state = _Check.idle;
        _error = null;
      });
      return;
    }
    setState(() => _state = _Check.checking);
    _debounce = Timer(Duration(milliseconds: now ? 0 : 550), () => _check(code));
  }

  Future<void> _check(String code) async {
    final seq = ++_seq;
    try {
      final r = await ref.read(apiClientProvider).get<dynamic>('/partners/codes/${Uri.encodeComponent(code)}/check');
      final d = r.data is Map ? (r.data['data'] ?? r.data) : null;
      if (!mounted || seq != _seq) return;
      setState(() {
        _state = d is Map && d['valid'] == true ? _Check.valid : _Check.invalid;
        _error = null;
      });
    } on DioException catch (e) {
      if (!mounted || seq != _seq) return;
      final status = e.response?.statusCode ?? 0;
      if (status == 400 || status == 404) {
        final body = e.response?.data;
        final detail = body is Map ? (body['detail'] ?? body) : null;
        final en = AppLocalizations.of(context).locale.languageCode == 'en';
        String? msg;
        if (detail is Map) msg = '${detail[en ? 'message_en' : 'message_ar'] ?? detail['message'] ?? ''}';
        setState(() {
          _state = _Check.invalid;
          _error = (msg == null || msg.isEmpty) ? null : msg;
        });
      } else {
        // No connection (or the server is busy): the server checks the code
        // again with the payment itself, so nothing is lost.
        setState(() => _state = _Check.offline);
      }
    } catch (_) {
      if (mounted && seq == _seq) setState(() => _state = _Check.offline);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Owner 16-12: one elegant liver-red card with white writing, always
    // visible, clearly marked «اختياري» so nobody thinks it is required.
    final l10n = AppLocalizations.of(context);
    const liver = [Color(0xFF9A1B33), Color(0xFF6E0F21)];
    const ok = Color(0xFF7CF0A6);
    const bad = Color(0xFFFFC2CB);
    final (Color tone, Widget? suffix, String hint) = switch (_state) {
      _Check.checking => (Colors.white70,
          const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 16, height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))), l10n.translate('partnerCodeOptional')),
      _Check.valid => (ok, const Icon(Icons.verified_rounded, color: ok), l10n.translate('partnerCodeValid')),
      _Check.invalid => (bad, const Icon(Icons.error_outline_rounded, color: bad),
          _error ?? l10n.translate('partnerCodeInvalid')),
      _Check.offline => (Colors.white70, const Icon(Icons.cloud_off_rounded, size: 20, color: Colors.white70),
          l10n.translate('partnerCodeLater')),
      _Check.idle => (Colors.white70, null, l10n.translate('partnerCodeOptional')),
    };
    final r = BorderRadius.circular(AppRadius.md);
    OutlineInputBorder border(Color c, [double w = 1]) =>
        OutlineInputBorder(borderRadius: r, borderSide: BorderSide(color: c, width: w));
    return Container(
      key: const Key('partner-code-card'),
      padding: EdgeInsets.fromLTRB(R.spacing(context, 14), R.spacing(context, 12), R.spacing(context, 14), R.spacing(context, 12)),
      decoration: BoxDecoration(
        gradient: const LinearGradient(begin: AlignmentDirectional.topStart, end: AlignmentDirectional.bottomEnd, colors: liver),
        borderRadius: BorderRadius.circular(AppRadius.cardRadius),
        border: Border.all(color: Colors.white.withValues(alpha: widget.glass ? 0.18 : 0.08)),
        boxShadow: [BoxShadow(color: liver.last.withValues(alpha: 0.28), blurRadius: 16, offset: const Offset(0, 6))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(9)),
              child: const Icon(Icons.campaign_rounded, size: 18, color: Colors.white),
            ),
            SizedBox(width: R.spacing(context, 10)),
            Expanded(
              child: Text(l10n.translate('partnerCodeAsk'),
                  style: TextStyle(fontFamily: 'Cairo', fontSize: R.fontSize(context, 15),
                      fontWeight: FontWeight.w800, color: Colors.white)),
            ),
            Container(
              key: const Key('partner-code-optional'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(99)),
              child: Text(l10n.translate('partnerCodeOptionalTag'),
                  style: TextStyle(fontFamily: 'Cairo', fontSize: R.fontSize(context, 12),
                      fontWeight: FontWeight.w800, color: liver.last, height: 1.3)),
            ),
          ]),
          SizedBox(height: R.spacing(context, 10)),
          TextField(
            key: const Key('partner-code-field'),
            controller: _c,
            onChanged: _schedule,
            textCapitalization: TextCapitalization.characters,
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.center,
            maxLength: 16,
            autocorrect: false,
            enableSuggestions: false,
            cursorColor: Colors.white,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9\- ]'))],
            style: TextStyle(fontFamily: 'Cairo', fontSize: R.fontSize(context, 17), letterSpacing: 3,
                fontWeight: FontWeight.w800, color: Colors.white),
            decoration: InputDecoration(
              counterText: '',
              isDense: true,
              hintText: l10n.translate('partnerCodeHint'),
              hintStyle: TextStyle(fontFamily: 'Cairo', color: Colors.white.withValues(alpha: 0.5),
                  letterSpacing: 0, fontWeight: FontWeight.w600, fontSize: R.fontSize(context, 14)),
              suffixIcon: suffix,
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.12),
              border: border(Colors.white.withValues(alpha: 0.3)),
              enabledBorder: border(_state == _Check.invalid ? bad : Colors.white.withValues(alpha: 0.3)),
              focusedBorder: border(_state == _Check.invalid ? bad : Colors.white, 1.5),
            ),
          ),
          SizedBox(height: R.spacing(context, 8)),
          Text(hint, style: TextStyle(fontFamily: 'Cairo', fontSize: R.font(context, 'caption'), color: tone, height: 1.45)),
        ],
      ),
    );
  }
}
