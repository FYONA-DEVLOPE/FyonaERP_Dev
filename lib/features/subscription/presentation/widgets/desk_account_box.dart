import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/desktop/desk_glass.dart';
import '../../../../core/localization/app_localizations.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../personal/data/merchant_api.dart';

/// The signed-in account's «الرقم المميز». Kept on the computer once read:
/// the box shows it at once the next time, with no internet too.
final deskAccountCodeProvider = StreamProvider.autoDispose<String>((ref) async* {
  final user = ref.watch(authProvider.select((s) => s.user?.id));
  if (user == null) {
    yield '';
    return;
  }
  final prefs = await SharedPreferences.getInstance();
  final key = 'desk_account_code_$user';
  final kept = prefs.getString(key) ?? '';
  // The kept number first: nothing waits for the server.
  yield kept;
  try {
    final code = (await ref.watch(merchantApiProvider).myCode().timeout(const Duration(seconds: 20))).trim();
    if (code.isEmpty || code == kept) return;
    await prefs.setString(key, code);
    yield code;
  } catch (_) {}
});

/// Computer, the Merchant-plan screen (owner 21-12): a small box with the
/// merchant's own details — name, mobile number, «الرقم المميز» — each one
/// copied with a click (he gives them to the marketer, to support, to the
/// one who pays for him).
class DeskAccountBox extends ConsumerWidget {
  const DeskAccountBox({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final user = ref.watch(authProvider).user;
    if (user == null) return const SizedBox.shrink();
    final name = (user.fullName ?? user.username ?? '').trim();
    final phone = (user.phone ?? '').trim();
    final code = ref.watch(deskAccountCodeProvider).valueOrNull ?? '';
    final rows = <Widget>[
      if (name.isNotEmpty)
        _Row(id: 'name', icon: Icons.person_rounded, label: l10n.translate('deskAccountName'), value: name),
      if (phone.isNotEmpty)
        _Row(
            id: 'phone',
            icon: Icons.phone_iphone_rounded,
            label: l10n.translate('deskAccountPhone'),
            value: phone,
            number: true),
      if (code.isNotEmpty)
        _Row(
            id: 'code',
            icon: Icons.tag_rounded,
            label: l10n.translate('debtPublicCodeLabel'),
            value: code,
            number: true,
            strong: true),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return GlassPanel(
      key: const ValueKey('desk-account-box'),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
      radius: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.badge_outlined, size: 18, color: DeskGlass.rose),
            const SizedBox(width: 8),
            Text(l10n.translate('deskAccountTitle'), style: DeskGlass.text(14, weight: FontWeight.w900)),
          ]),
          const SizedBox(height: 8),
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: Colors.white.withAlpha(22)),
            rows[i],
          ],
        ],
      ),
    );
  }
}

class _Row extends StatefulWidget {
  const _Row({
    required this.id,
    required this.icon,
    required this.label,
    required this.value,
    this.number = false,
    this.strong = false,
  });
  final String id;
  final IconData icon;
  final String label;
  final String value;
  final bool number;
  final bool strong;

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  bool _copied = false;
  bool _hover = false;
  Timer? _back;

  @override
  void dispose() {
    _back?.cancel();
    super.dispose();
  }

  void _copy() {
    Clipboard.setData(ClipboardData(text: widget.value));
    setState(() => _copied = true);
    _back?.cancel();
    _back = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        key: ValueKey('desk-account-copy-${widget.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: _copy,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
          decoration: BoxDecoration(
            color: Colors.white.withAlpha(_hover ? 16 : 0),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Icon(widget.icon, size: 17, color: Colors.white.withAlpha(170)),
              const SizedBox(width: 10),
              Text(widget.label, style: DeskGlass.text(12, alpha: 0.7)),
              const SizedBox(width: 12),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: SelectableText(
                    widget.value,
                    maxLines: 1,
                    // Numbers read left to right in every language.
                    textDirection: widget.number ? TextDirection.ltr : null,
                    onTap: _copy,
                    style: DeskGlass.text(widget.strong ? 15 : 13.5, weight: FontWeight.w800)
                        .copyWith(letterSpacing: widget.strong ? 1.2 : null),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Tooltip(
                message: l10n.translate(_copied ? 'copied' : 'copy'),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  child: Icon(
                    _copied ? Icons.check_circle_rounded : Icons.copy_rounded,
                    key: ValueKey(_copied),
                    size: 17,
                    color: _copied ? DeskGlass.ok : Colors.white.withAlpha(_hover ? 230 : 150),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
