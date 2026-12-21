import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import 'ui.dart';

/// «رقم المسوق» (owner 21-12): while his sign-up waits, the new marketer
/// types the number (or code) of the marketer who brought him. Once the
/// administration approves him he joins that marketer's team. Optional.
class SponsorField extends ConsumerStatefulWidget {
  const SponsorField({super.key});
  @override
  ConsumerState<SponsorField> createState() => SponsorFieldState();
}

class SponsorFieldState extends ConsumerState<SponsorField> {
  final _ctl = TextEditingController();
  bool _busy = false, _edit = false;
  String? _error;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  /// Saves a number that was typed but not confirmed yet. False = it was
  /// refused (the message is shown under the field).
  Future<bool> flush() async {
    if (_ctl.text.trim().isEmpty) return true;
    return _save(_ctl.text);
  }

  Future<bool> _save(String raw) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(apiProvider).put('/partners/me/sponsor', {'ref': raw.trim()});
      await ref.read(sessionProvider.notifier).reload();
      HapticFeedback.lightImpact();
      if (mounted) {
        setState(() {
          _busy = false;
          _edit = false;
          _ctl.clear();
        });
      }
      return true;
    } on ApiError catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
      return false;
    } catch (_) {
      if (mounted) setState(() => _busy = false);
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    final sponsor = map(ref.watch(sessionProvider).me['sponsor']);
    if (sponsor.isNotEmpty && !_edit) {
      return Box(
        key: const ValueKey('sponsor-set'),
        padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 6, 10),
        child: Row(children: [
          const Ic(HugeIcons.strokeRoundedUserGroup, color: Fy.success),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(ref.tr('sponsorJoin', {'name': str(sponsor['full_name'])}), style: const TextStyle(fontWeight: FontWeight.w800)),
              Text(ref.tr('sponsorAfter'), style: TextStyle(color: p.text2, fontSize: 12)),
            ]),
          ),
          TextButton(onPressed: _busy ? null : () => setState(() => _edit = true), child: Text(ref.tr('sponsorChange'))),
        ]),
      );
    }
    return Box(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Ic(HugeIcons.strokeRoundedUserGroup, color: Fy.primary),
          const SizedBox(width: 10),
          Expanded(child: Text(ref.tr('sponsorTitle'), style: const TextStyle(fontWeight: FontWeight.w900))),
        ]),
        const SizedBox(height: 4),
        Text(ref.tr('sponsorHint'), style: TextStyle(color: p.text2, fontSize: 12.5, height: 1.6)),
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: TextField(
              key: const ValueKey('sponsor-input'),
              controller: _ctl,
              textDirection: TextDirection.ltr,
              textInputAction: TextInputAction.done,
              onSubmitted: (v) => v.trim().isEmpty ? null : _save(v),
              onChanged: (_) => _error == null ? null : setState(() => _error = null),
              decoration: InputDecoration(hintText: ref.tr('sponsorField'), errorText: _error, errorMaxLines: 3),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 96,
            child: Btn(ref.tr('sponsorCheck'), key: const ValueKey('sponsor-check'), busy: _busy, onPressed: () {
              if (_ctl.text.trim().isEmpty) {
                if (sponsor.isNotEmpty) {
                  _save(''); // emptied on purpose: out of the team
                } else {
                  setState(() => _error = ref.tr('sponsorEmpty'));
                }
                return;
              }
              _save(_ctl.text);
            }),
          ),
        ]),
      ]),
    );
  }
}
