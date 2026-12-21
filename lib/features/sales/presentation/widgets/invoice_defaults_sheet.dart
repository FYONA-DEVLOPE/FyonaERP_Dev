import 'package:flutter/material.dart';
import 'package:fyona_flutter/core/desktop/desk_popups.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../shared/widgets/business_selection_sheet.dart';
import '../../../branches/data/branch_scope.dart';
import '../providers/invoice_defaults.dart';
import '../providers/sale_providers.dart';
import 'sale_field.dart';
import 'sale_payment_section.dart' show openBankCurrencyPicker;

/// The branch the invoice form is open in (as the invoice pages name it).
String invoicePlaceNow() =>
    '${BranchScope.organizationId ?? ''}|${BranchScope.allMode ? 'all' : (BranchScope.branchId ?? '')}';

/// Owner 16-12: a small pencil beside «الدفع». The merchant chooses what
/// every new invoice of this kind starts with — the payment mode and the
/// account (its bank and currency). Sale and purchase are kept apart.
class InvoiceDefaultsPencil extends StatelessWidget {
  /// `sale` or `purchase`.
  final String kind;

  /// The invoice is a debt on a customer / supplier (owner 21-12b): its own
  /// choice, kept apart — the account, its currency, and «دفع جزئي» or «دين».
  final bool debt;
  final Future<List<Map<String, String>>> Function() accounts;

  /// Saved: the invoice on the screen takes the new choice too.
  final void Function(InvoiceDefaults chosen, SalePaymentRow? row) onSaved;

  const InvoiceDefaultsPencil({
    super.key,
    required this.kind,
    required this.accounts,
    required this.onSaved,
    this.debt = false,
  });

  String get _store => debt ? '${kind}_debt' : kind;

  Future<void> _open(BuildContext context) async {
    final place = invoicePlaceNow();
    final list = await accounts().catchError((_) => const <Map<String, String>>[]);
    final current = await loadInvoiceDefaults(_store, place);
    if (!context.mounted) return;
    final chosen = await showFySheet<InvoiceDefaults>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => _DefaultsSheet(kind: kind, accounts: list, current: current, debt: debt),
    );
    if (chosen == null || place != invoicePlaceNow()) return;
    await saveInvoiceDefaults(_store, place, chosen);
    // A debt with no account chosen takes no account by itself.
    final row = debt && chosen.accountId == null && chosen.mode != 1
        ? null
        : await defaultPaymentRow(list, place, _store, chosen);
    if (!context.mounted) return;
    onSaved(chosen, row);
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: AppLocalizations.of(context).translate('invDefaultsTitle'),
      child: InkWell(
        key: Key('invoice-defaults-pencil-$_store'),
        borderRadius: BorderRadius.circular(8),
        onTap: () => _open(context),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(Icons.edit_outlined, size: 18, color: AppColors.textSecondary),
        ),
      ),
    );
  }
}

class _DefaultsSheet extends StatefulWidget {
  final String kind;
  final List<Map<String, String>> accounts;
  final InvoiceDefaults current;
  final bool debt;
  const _DefaultsSheet({required this.kind, required this.accounts, required this.current, this.debt = false});

  @override
  State<_DefaultsSheet> createState() => _DefaultsSheetState();
}

class _DefaultsSheetState extends State<_DefaultsSheet> {
  static const _modes = ['salePaidFull', 'salePaidPartial', 'salePaidCredit'];
  // A debt is never «paid in full»: partial payment or debt only.
  late int _mode = widget.debt ? (widget.current.mode == 1 ? 1 : 2) : (widget.current.mode ?? 0);
  late Map<String, String>? _account = _find(widget.current.accountId);

  Map<String, String>? _find(String? id) {
    if (id == null) return null;
    for (final a in widget.accounts) {
      if (a['id'] == id) return a;
    }
    return null;
  }

  String _accountLabel(AppLocalizations l10n) {
    final a = _account;
    if (a == null) return l10n.translate('invDefaultsCash');
    final bank = a['bank'] ?? '', name = a['name'] ?? '';
    final label = bank.isEmpty ? name : (name.isEmpty ? bank : '$bank - $name');
    return '$label · ${(a['currency'] ?? '').toUpperCase()}';
  }

  Future<void> _pickMode() async {
    final l10n = AppLocalizations.of(context);
    final picked = await showBusinessSelectionSheet<int>(
      context: context,
      title: l10n.translate('saleChoosePayMode'),
      selected: _mode,
      items: [
        for (var i = widget.debt ? 1 : 0; i < _modes.length; i++)
          BizSheetItem(
            value: i,
            title: l10n.translate(_modes[i]),
            icon: i == 0
                ? Icons.check_circle_outline
                : (i == 1 ? Icons.pie_chart_outline : Icons.schedule_outlined),
          ),
      ],
    );
    if (picked != null && mounted) setState(() => _mode = picked);
  }

  Future<void> _pickAccount() async {
    final picked = await openBankCurrencyPicker(context, widget.accounts, selectedId: _account?['id']);
    if (picked != null && mounted) setState(() => _account = picked.account);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    Widget label(String key) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(l10n.translate(key),
              style: TextStyle(fontFamily: 'Cairo', fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
        );
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 18, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.translate(widget.debt
                  ? (widget.kind == 'sale' ? 'invDefaultsDebtSale' : 'invDefaultsDebtPurchase')
                  : (widget.kind == 'sale' ? 'invDefaultsSale' : 'invDefaultsPurchase')),
              style: TextStyle(fontFamily: 'Cairo', fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
            ),
            const SizedBox(height: 4),
            Text(l10n.translate(widget.debt ? 'invDefaultsDebtHint' : 'invDefaultsHint'),
                style: TextStyle(fontFamily: 'Cairo', fontSize: 12.5, color: AppColors.textSecondary)),
            const SizedBox(height: 16),
            label(widget.debt ? 'invDefaultsDebtMode' : 'salePayMode'),
            SaleField(
              key: const Key('invoice-defaults-mode'),
              value: l10n.translate(_modes[_mode]),
              placeholder: l10n.translate('saleTapToSelectPayMode'),
              onTap: _pickMode,
            ),
            const SizedBox(height: 12),
            label('invDefaultsAccount'),
            SaleField(
              key: const Key('invoice-defaults-account'),
              value: _accountLabel(l10n),
              placeholder: l10n.translate('saleTapToSelectPayAccount'),
              onTap: _pickAccount,
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('invoice-defaults-save'),
                onPressed: () => Navigator.pop(context, InvoiceDefaults(mode: _mode, accountId: _account?['id'])),
                child: Text(l10n.translate('save'), style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
