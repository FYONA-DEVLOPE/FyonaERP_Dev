import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/desktop/desk_popups.dart';
import '../../../../core/localization/app_localizations.dart';
import '../../../../core/responsive/r_api.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../shared/widgets/fyona_text_field.dart';
import '../../../sales/presentation/providers/sale_providers.dart';
import '../../data/invoice_rate_lookup.dart';

/// Under a product line priced in another currency than the invoice's
/// (owner 21-12): the rate its price was converted by, and a pencil to
/// change it. A product at 2000 «ريال يمني قديم» on an invoice in «ريال
/// يمني جديد» shows its converted price and «1 قديم = 2.91 جديد ✎».
///
/// [reprice] prices the invoice's lines again after the merchant's rate was
/// stored (it applies to every line priced in the same currency).
class InvoiceLineRate extends StatelessWidget {
  const InvoiceLineRate({super.key, required this.item, required this.invoiceCurrency, required this.reprice});
  final SaleItem item;
  final String invoiceCurrency;
  final VoidCallback reprice;

  /// The currency this line's price comes from, when it is not the invoice's.
  static String? sourceOf(SaleItem item, String invoiceCurrency) {
    if (item.productId == null || item.priceManual || invoiceCurrency.isEmpty) return null;
    final from = (item.priceCurrency ?? item.sellPrices?.keys.firstOrNull ?? '').toUpperCase();
    if (from.isEmpty || from == invoiceCurrency.toUpperCase()) return null;
    // A price kept in the invoice's own currency needs no rate.
    if (item.sellPrices?.containsKey(invoiceCurrency) ?? false) return null;
    return from;
  }

  /// The rate written the way people say it: the dearer currency first
  /// («1 دولار = 534 ريال», never «1 ريال = 0.0019 دولار»).
  static ({String one, String many, double rate, bool inverted}) spoken(String from, String to, double rate) =>
      rate >= 1 ? (one: from, many: to, rate: rate, inverted: false) : (one: to, many: from, rate: 1 / rate, inverted: true);

  static String number(double v) {
    final s = v >= 100 ? v.toStringAsFixed(2) : v.toStringAsFixed(v >= 1 ? 4 : 6);
    return s.contains('.') ? s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '') : s;
  }

  @override
  Widget build(BuildContext context) {
    final from = sourceOf(item, invoiceCurrency);
    if (from == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final rate = item.exchangeRateUsed ?? 0;
    final has = rate > 0 && rate.isFinite;
    final color = has ? AppColors.textSecondary : AppColors.danger;
    final String text;
    if (has) {
      final s = spoken(from, invoiceCurrency, rate);
      text = '1 ${currencyName(s.one)} = ${number(s.rate)} ${currencyName(s.many)}';
    } else {
      text = l10n.translate('invLineRateNeeded');
    }
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 2),
      child: InkWell(
        key: const Key('invLineRateEdit'),
        borderRadius: BorderRadius.circular(8),
        onTap: () => _edit(context, from, has ? rate : 0),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.currency_exchange_rounded, size: 14, color: color),
            const SizedBox(width: 5),
            Flexible(
              child: Text(text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: R.fontSize(context, 11.5),
                      fontWeight: FontWeight.w600,
                      color: color)),
            ),
            const SizedBox(width: 6),
            Tooltip(
              message: l10n.translate('invLineRateEdit'),
              child: const Icon(Icons.edit_rounded, size: 15, color: AppColors.primary),
            ),
          ]),
        ),
      ),
    );
  }

  Future<void> _edit(BuildContext context, String from, double current) async {
    final l10n = AppLocalizations.of(context);
    final to = invoiceCurrency;
    // Asked the way it is shown; with no rate yet, the dearer side is not
    // known: «1 [product's currency] = ? [invoice's currency]».
    final s = current > 0 ? spoken(from, to, current) : (one: from, many: to, rate: 0.0, inverted: false);
    final ctrl = TextEditingController(text: current > 0 ? number(s.rate) : '');
    final typed = await showFyDialog<double>(
      context: context,
      builder: (ctx) {
        void done() {
          final v = double.tryParse(ctrl.text.trim().replaceAll(',', '').replaceAll('٫', '.'));
          if (v != null && v > 0 && v.isFinite) Navigator.of(ctx).pop(v);
        }

        return AlertDialog(
          backgroundColor: AppColors.surface,
          title: Text(l10n.translate('invLineRateEdit'),
              style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('1 ${currencyName(s.one)} =',
                style: TextStyle(fontFamily: 'Cairo', color: AppColors.textSecondary)),
            const SizedBox(height: 8),
            FyonaTextField(
              key: const Key('invLineRateField'),
              controller: ctrl,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,٫]'))],
              textAlign: TextAlign.center,
              style: const TextStyle(fontFamily: 'Cairo', fontSize: 18, fontWeight: FontWeight.w700),
              decoration: InputDecoration(
                suffixText: currencyName(s.many),
                suffixStyle: const TextStyle(fontFamily: 'Cairo'),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onSubmitted: (_) => done(),
            ),
            const SizedBox(height: 8),
            Text(l10n.translate('invLineRateHint'),
                style: TextStyle(fontFamily: 'Cairo', fontSize: 11.5, color: AppColors.textSecondary)),
          ]),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(l10n.translate('cancel'),
                  style: TextStyle(fontFamily: 'Cairo', color: AppColors.textSecondary)),
            ),
            FilledButton(
              key: const Key('invLineRateSave'),
              onPressed: done,
              child: Text(l10n.translate('save'), style: const TextStyle(fontFamily: 'Cairo')),
            ),
          ],
        );
      },
    );
    if (typed == null) return;
    setTypedInvoiceRate(from, to, s.inverted ? 1 / typed : typed);
    reprice();
  }
}
