import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/di/providers.dart' show apiClientProvider;
import '../../../../core/localization/app_localizations.dart';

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
  /// [startOpen]: the box is already open (the step shown after «ادفع الآن»).
  const PartnerCodeField({super.key, this.glass = false, this.startOpen = false});

  final bool glass;
  final bool startOpen;

  @override
  ConsumerState<PartnerCodeField> createState() => _PartnerCodeFieldState();
}

class _PartnerCodeFieldState extends ConsumerState<PartnerCodeField> {
  late final TextEditingController _c = TextEditingController(text: ref.read(partnerCodeProvider));
  _Check _state = _Check.idle;
  // Owner 16-12b: hidden by default — a small strip the customer opens and
  // closes himself (open by itself only when a code is already typed).
  late bool _open = widget.startOpen || _c.text.isNotEmpty;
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
    // Owner 16-12b: a small, neat liver-red rectangle with white writing,
    // clearly «اختياري», closed until the customer opens it.
    final l10n = AppLocalizations.of(context);
    const liver = [Color(0xFF9A1B33), Color(0xFF6E0F21)];
    const ok = Color(0xFF7CF0A6);
    const bad = Color(0xFFFFC2CB);
    final (Color tone, Widget? suffix, String hint) = switch (_state) {
      _Check.checking => (Colors.white70,
          const Padding(padding: EdgeInsets.all(10), child: SizedBox(width: 14, height: 14,
              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))), ''),
      _Check.valid => (ok, const Icon(Icons.verified_rounded, color: ok, size: 20), l10n.translate('partnerCodeValid')),
      _Check.invalid => (bad, const Icon(Icons.error_outline_rounded, color: bad, size: 20),
          _error ?? l10n.translate('partnerCodeInvalid')),
      _Check.offline => (Colors.white70, const Icon(Icons.cloud_off_rounded, size: 18, color: Colors.white70),
          l10n.translate('partnerCodeLater')),
      _Check.idle => (Colors.white70, null, ''),
    };
    final r = BorderRadius.circular(10);
    OutlineInputBorder border(Color c, [double w = 1]) =>
        OutlineInputBorder(borderRadius: r, borderSide: BorderSide(color: c, width: w));
    final filled = _state == _Check.valid;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: AnimatedContainer(
        key: const Key('partner-code-card'),
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        constraints: BoxConstraints(maxWidth: _open ? 420 : 260),
        decoration: BoxDecoration(
          gradient: const LinearGradient(begin: AlignmentDirectional.topStart, end: AlignmentDirectional.bottomEnd, colors: liver),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white.withValues(alpha: widget.glass ? 0.18 : 0.08)),
          boxShadow: [BoxShadow(color: liver.last.withValues(alpha: 0.22), blurRadius: 10, offset: const Offset(0, 3))],
        ),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          alignment: AlignmentDirectional.topStart,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              // the strip: tap to show / hide
              InkWell(
                key: const Key('partner-code-toggle'),
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _open = !_open);
                },
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.campaign_rounded, size: 17, color: Colors.white),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(l10n.translate('partnerCodeAsk'), maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontFamily: 'Cairo', fontSize: 13, fontWeight: FontWeight.w800, color: Colors.white)),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      key: const Key('partner-code-optional'),
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(99)),
                      child: Text(l10n.translate('partnerCodeOptionalTag'),
                          style: TextStyle(fontFamily: 'Cairo', fontSize: 10.5, fontWeight: FontWeight.w800, color: liver.last, height: 1.35)),
                    ),
                    if (filled && !_open) ...[
                      const SizedBox(width: 6),
                      const Icon(Icons.verified_rounded, color: ok, size: 16),
                    ],
                    const SizedBox(width: 4),
                    AnimatedRotation(
                      turns: _open ? .5 : 0,
                      duration: const Duration(milliseconds: 240),
                      child: const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white, size: 20),
                    ),
                  ]),
                ),
              ),
              if (_open)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 9),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                    SizedBox(
                      height: 40,
                      child: TextField(
                        key: const Key('partner-code-field'),
                        controller: _c,
                        onChanged: _schedule,
                        textCapitalization: TextCapitalization.characters,
                        textDirection: TextDirection.ltr,
                        textAlign: TextAlign.center,
                        textAlignVertical: TextAlignVertical.center,
                        maxLength: 16,
                        autocorrect: false,
                        enableSuggestions: false,
                        cursorColor: Colors.white,
                        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9\- ]'))],
                        style: const TextStyle(fontFamily: 'Cairo', fontSize: 15, letterSpacing: 2.5,
                            fontWeight: FontWeight.w800, color: Colors.white),
                        decoration: InputDecoration(
                          counterText: '',
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          hintText: l10n.translate('partnerCodeHint'),
                          hintStyle: TextStyle(fontFamily: 'Cairo', color: Colors.white.withValues(alpha: 0.5),
                              letterSpacing: 0, fontWeight: FontWeight.w600, fontSize: 12.5),
                          suffixIcon: suffix,
                          suffixIconConstraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                          filled: true,
                          fillColor: Colors.white.withValues(alpha: 0.12),
                          border: border(Colors.white.withValues(alpha: 0.3)),
                          enabledBorder: border(_state == _Check.invalid ? bad : Colors.white.withValues(alpha: 0.3)),
                          focusedBorder: border(_state == _Check.invalid ? bad : Colors.white, 1.4),
                        ),
                      ),
                    ),
                    if (hint.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(hint, style: TextStyle(fontFamily: 'Cairo', fontSize: 11, color: tone, height: 1.35)),
                    ],
                  ]),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Owner 17-12c: the marketer code is asked ONCE, after «ادفع الآن» and
/// before the payment is confirmed. Where the payment leaves this screen at
/// once (Apple's own sheet, the card page in the browser on iPhone) this
/// small step comes first. True = go on to pay; false = the customer closed
/// it (nothing is charged).
Future<bool> showPartnerCodeStep(BuildContext context) async {
  final go = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheet) {
      final l10n = AppLocalizations.of(sheet);
      final theme = Theme.of(sheet);
      return Padding(
        key: const Key('partner-code-step'),
        padding: EdgeInsets.fromLTRB(18, 0, 18, 16 + MediaQuery.viewInsetsOf(sheet).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.translate('partnerCodeStepTitle'),
                style: TextStyle(fontFamily: 'Cairo', fontSize: 16.5, fontWeight: FontWeight.w800,
                    color: theme.colorScheme.onSurface)),
            const SizedBox(height: 4),
            Text(l10n.translate('partnerCodeStepHint'),
                style: TextStyle(fontFamily: 'Cairo', fontSize: 12.5, height: 1.5, color: theme.hintColor)),
            const SizedBox(height: 14),
            const PartnerCodeField(key: Key('step-partner-code'), startOpen: true),
            const SizedBox(height: 16),
            SizedBox(
              height: 50,
              child: FilledButton(
                key: const Key('partner-code-step-continue'),
                onPressed: () => Navigator.of(sheet).pop(true),
                child: Text(l10n.translate('partnerCodeStepContinue'),
                    style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w800, fontSize: 14.5)),
              ),
            ),
          ],
        ),
      );
    },
  );
  return go == true;
}
