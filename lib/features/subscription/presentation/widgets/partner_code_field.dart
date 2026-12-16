import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/di/providers.dart' show apiClientProvider;
import '../../../../core/localization/app_localizations.dart';
import '../../../../core/responsive/r_api.dart';
import '../../../../core/theme/app_colors.dart';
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
  late bool _open = _c.text.isNotEmpty;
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
    final l10n = AppLocalizations.of(context);
    final glass = widget.glass;
    final ink = glass ? Colors.white : AppColors.textPrimary;
    final soft = glass ? Colors.white70 : AppColors.textSecondary;
    final line = glass ? Colors.white24 : AppColors.border;
    final accent = glass ? const Color(0xFFFF8FA3) : AppColors.primary;
    if (!_open) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          key: const Key('partner-code-open'),
          onPressed: () => setState(() => _open = true),
          icon: Icon(Icons.campaign_outlined, size: 18, color: accent),
          label: Text(l10n.translate('partnerCodeAsk'),
              style: TextStyle(fontFamily: 'Cairo', fontSize: R.font(context, 'caption'),
                  color: accent, fontWeight: FontWeight.w600)),
        ),
      );
    }
    final (Color tone, Widget? suffix, String? hint) = switch (_state) {
      _Check.checking => (soft,
          const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 16, height: 16,
              child: CircularProgressIndicator(strokeWidth: 2))), null),
      _Check.valid => (AppColors.success, const Icon(Icons.verified_rounded, color: AppColors.success),
          l10n.translate('partnerCodeValid')),
      _Check.invalid => (AppColors.danger, const Icon(Icons.error_outline_rounded, color: AppColors.danger),
          _error ?? l10n.translate('partnerCodeInvalid')),
      _Check.offline => (soft, Icon(Icons.cloud_off_rounded, size: 20, color: soft),
          l10n.translate('partnerCodeLater')),
      _Check.idle => (soft, null, l10n.translate('partnerCodeOptional')),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('partner-code-field'),
          controller: _c,
          onChanged: _schedule,
          textCapitalization: TextCapitalization.characters,
          textDirection: TextDirection.ltr,
          maxLength: 16,
          autocorrect: false,
          enableSuggestions: false,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9\- ]'))],
          style: TextStyle(fontFamily: 'Cairo', fontSize: R.fontSize(context, 15), letterSpacing: 2,
              fontWeight: FontWeight.w700, color: ink),
          decoration: InputDecoration(
            counterText: '',
            labelText: l10n.translate('partnerCodeLabel'),
            labelStyle: TextStyle(fontFamily: 'Cairo', color: soft),
            prefixIcon: Icon(Icons.campaign_outlined, color: soft),
            suffixIcon: suffix,
            filled: true,
            fillColor: glass ? Colors.white.withValues(alpha: 0.07) : AppColors.surface,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md),
                borderSide: BorderSide(color: line)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md),
                borderSide: BorderSide(color: _state == _Check.invalid ? AppColors.danger : line)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md),
                borderSide: BorderSide(color: tone == soft ? accent : tone, width: 1.4)),
          ),
        ),
        if (hint != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 6, top: 6),
            child: Text(hint, style: TextStyle(fontFamily: 'Cairo', fontSize: R.font(context, 'caption'), color: tone)),
          ),
      ],
    );
  }
}
