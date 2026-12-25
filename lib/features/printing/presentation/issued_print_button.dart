import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/desktop/desktop_edition.dart';
import '../../../core/desktop/desktop_shortcuts.dart';
import '../../../core/localization/app_localizations.dart';
import '../../../core/responsive/r_api.dart';
import '../../core_business/data/local_directory/directory_pilot.dart';
import '../../invoices/data/invoice_design_models.dart';
import 'direct_print.dart';
import 'pages/print_page.dart';

/// The invoice issued last, whatever it is: a sale, a purchase or a return.
/// The computer's print key prints it, also after its window was closed.
class IssuedInvoice {
  const IssuedInvoice({
    required this.load,
    required this.isPurchase,
    this.isReturn = false,
    this.localPresets,
    this.scope,
  });

  /// The invoice as it is printed; null when it could not be read.
  final Future<Map<String, dynamic>?> Function() load;
  final bool isPurchase, isReturn;
  final Map<String, InvoiceDesignPreset>? localPresets;

  /// The store it belongs to: never printed from another one.
  final Object? scope;

  static IssuedInvoice? last;

  /// Prints with the saved default settings and tells when it ended; with
  /// none saved the print centre opens. Null when nothing was printed.
  Future<bool?> print(BuildContext context, WidgetRef ref) async {
    final direct = await DirectPrint.ready(ref);
    final invoice = await load();
    if (invoice == null || !context.mounted) return null;
    if (direct != null) {
      return DirectPrint.start(context, direct, invoice: invoice, isPurchase: isPurchase, isReturn: isReturn, localPresets: localPresets);
    }
    await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
      builder: (_) => InvoicePrintPage(invoice: invoice, isPurchase: isPurchase, isReturn: isReturn, localPresets: localPresets),
    ));
    return null;
  }

  /// The computer's print key pressed with no «issued» window open.
  static void printLast(BuildContext context, WidgetRef ref) {
    final it = last;
    if (it == null || it.scope != ref.read(businessLocalLedgerScopeProvider)) {
      DirectPrint.say(AppLocalizations.of(context).translate('printNothingIssued'), const Color(0xFF334155));
      return;
    }
    unawaited(it.print(context, ref));
  }
}

/// «طباعة» right under «بيع جديد» (owner 25-12b). One press prints with the
/// saved settings: the button pales and turns while the printer works, the
/// window stays, and «new invoice» or ✕ can be pressed meanwhile — the job
/// goes on without the window.
class IssuedPrintButton extends ConsumerStatefulWidget {
  const IssuedPrintButton({super.key, required this.issued, this.height = 54});
  final IssuedInvoice issued;
  final double height;

  @override
  ConsumerState<IssuedPrintButton> createState() => _IssuedPrintButtonState();
}

class _IssuedPrintButtonState extends ConsumerState<IssuedPrintButton> {
  bool _printing = false, _done = false;

  @override
  void initState() {
    super.initState();
    IssuedInvoice.last = widget.issued;
    if (DesktopEdition.enabled) HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    if (DesktopEdition.enabled) HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return false;
    if (ref.read(desktopShortcutsProvider).actionFor(event) != DesktopAction.printInvoice) return false;
    unawaited(_print());
    return true;
  }

  Future<void> _print() async {
    if (_printing) return;
    setState(() {
      _printing = true;
      _done = false;
    });
    bool? ok;
    try {
      ok = await widget.issued.print(context, ref);
    } finally {
      if (mounted) {
        setState(() {
          _printing = false;
          _done = ok == true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final keys = DesktopEdition.enabled ? ref.watch(desktopShortcutsProvider) : null;
    final hint = keys != null && keys.isOn(DesktopAction.printInvoice) ? '  (${keys.keys[DesktopAction.printInvoice]!.label})' : '';
    const ink = Color(0xFF334155);
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 180),
      opacity: _printing ? .55 : 1,
      child: SizedBox(
        width: double.infinity,
        height: widget.height,
        child: FilledButton.icon(
          key: const Key('issued-print'),
          onPressed: _printing ? null : _print,
          style: FilledButton.styleFrom(
            backgroundColor: ink,
            foregroundColor: Colors.white,
            disabledBackgroundColor: ink,
            disabledForegroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          icon: _printing
              ? const SizedBox(key: Key('issued-printing'), width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
              : Icon(_done ? Icons.check_circle_rounded : Icons.print_rounded, size: 20),
          label: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '${l10n.translate('salePrint')}$hint',
              maxLines: 1,
              style: TextStyle(fontFamily: 'Cairo', fontSize: R.fontSize(context, 15), height: 1.5, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ),
    );
  }
}
