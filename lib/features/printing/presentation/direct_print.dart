import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/app_localizations.dart';
import '../../../core/router/shell_keys.dart';
import '../../../core/theme/app_colors.dart';
import '../../invoices/data/invoice_design_models.dart';
import '../../invoices/presentation/providers/invoice_design_provider.dart';
import '../domain/printer_models.dart';
import 'providers/printing_providers.dart';

/// Printing straight from the «invoice issued» window (owner 24-12-2026):
/// with the default settings, without opening the print centre. The job
/// goes on after the window is closed; its result is said in one short line
/// at the bottom.
abstract final class DirectPrint {
  /// The defaults to print with now, or null when the print centre must
  /// open (direct printing off, or no printer chosen yet).
  static Future<PrintDefaults?> ready(WidgetRef ref) async {
    final d = await ref.read(printServiceProvider).loadDefaults();
    return d.ready ? d : null;
  }

  /// Starts the job at once; completes when it ended (true = printed or
  /// handed to the printer). Nothing depends on the caller staying open.
  static Future<bool> start(
    BuildContext context,
    PrintDefaults d, {
    required Map<String, dynamic> invoice,
    required bool isPurchase,
    bool isReturn = false,
    Map<String, InvoiceDesignPreset>? localPresets,
  }) {
    final read = ProviderScope.containerOf(context, listen: false).read;
    final l10n = AppLocalizations.of(context);
    final prefs = d.prefs;
    final templateId = '${isReturn ? 'return_' : ''}${prefs.paper.templateId}';
    final design = localPresets == null
        ? read(invoiceDesignProvider.notifier).getPreset(templateId)
        : localPresets[templateId] ?? InvoiceDesignPreset.defaults(templateId);
    say(l10n.translate('printDirectStarted').replaceAll('{printer}', prefs.printer!.name), AppColors.primary);
    PrintProgress? last;
    final ended = Completer<bool>();
    read(printServiceProvider)
        .print(
          invoice: invoice,
          design: design,
          isPurchase: isPurchase,
          printer: prefs.printer!,
          paper: prefs.paper,
          templateId: templateId,
          copies: prefs.copies,
          autoCut: prefs.autoCut,
          // The user pressed «print» on a fresh invoice: a second copy he
          // asks for from here is meant.
          force: true,
          color: prefs.color && !prefs.paper.isThermal,
        )
        .listen((p) => last = p, onError: (_) {}, onDone: () {
      final end = last;
      if (end == null || end.stage == PrintStage.failed) {
        say(l10n.translate(end?.error ?? 'printErrPrinter'), AppColors.danger);
      } else if (end.stage == PrintStage.done) {
        say(l10n.translate(end.confirmed ? 'printPrinted' : 'printSentNoConfirm'), end.confirmed ? AppColors.success : AppColors.info);
      }
      ended.complete(end?.stage == PrintStage.done);
    });
    return ended.future;
  }

  static void say(String text, Color color) {
    final ctx = rootNavigatorKey.currentContext;
    if (ctx == null) return;
    final messenger = ScaffoldMessenger.maybeOf(ctx);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: color,
        duration: const Duration(seconds: 4),
        content: Text(text, style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w700, color: Colors.white)),
      ));
  }
}
