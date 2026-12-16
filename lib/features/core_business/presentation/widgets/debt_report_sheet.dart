import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/desktop/desk_popups.dart';
import '../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/document_number.dart';
import '../../../../core/utils/storage_util.dart';
import '../../../branches/data/branch_scope.dart';
import '../../../employees/presentation/providers/employee_providers.dart';
import '../../data/local_directory/directory_database.dart';
import '../../data/local_directory/directory_party.dart';
import '../../data/local_directory/directory_pilot.dart';
import '../../data/local_directory/directory_scope.dart';
import '../../data/local_ledger/business_debt_statement_model.dart';
import '../pdf/debt_statement_pdf.dart';
import '../providers/business_ledger_session.dart';
import 'debt_widgets.dart';

/// Permissions the printable debt statement needs: the debts themselves,
/// the people on that side, and leave to export reports.
List<String> debtReportPermissions(DirectoryPartyKind kind) => [
  'debts.details',
  '${kind.name}s.details',
  'reports.export',
];

/// Whether the «التقارير» button shows: a single branch on this device's
/// ledger, with the three permissions.
bool watchDebtReportAllowed(WidgetRef ref, DirectoryPartyKind kind) {
  final scope = ref.watch(businessLocalLedgerScopeProvider);
  final granted = [
    for (final key in debtReportPermissions(kind))
      ref.watch(employeeCanProvider(key)),
  ].every((ok) => ok);
  return scope != null && scope.canRead(kind) && granted;
}

String _day(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// The period a statement covers: everything, this month, or two days.
({String? from, String? to}) debtReportPeriod(
  String period,
  DateTime? from,
  DateTime? to, {
  DateTime? now,
}) {
  final today = now ?? DateTime.now();
  return switch (period) {
    'month' => (
      from: _day(DateTime(today.year, today.month, 1)),
      to: _day(DateTime(today.year, today.month + 1, 0)),
    ),
    'range' when from != null && to != null => (from: _day(from), to: _day(to)),
    _ => (from: null, to: null),
  };
}

/// Reads the debts and draws the PDF. Returns null when there is nothing to
/// print in the period.
Future<File?> buildDebtReportFile(
  WidgetRef ref,
  DirectoryAccess scope,
  DirectoryPartyKind kind, {
  required bool isAr,
  DirectoryPartyReference? party,
  String? partyName,
  String? dateFrom,
  String? dateTo,
  DateTime? now,
}) async {
  final rows = await withBusinessLedger(
    ref,
    scope,
    BusinessLedgerAction.readDebt,
    debtReportPermissions(kind),
    (ledger, grant) => ledger.debtStatement(
      grant,
      kind,
      party: party,
      dateFrom: dateFrom,
      dateTo: dateTo,
    ),
  );
  if (rows.isEmpty) return null;
  if (party != null && rows.any((r) => DocumentSerials.missing(r['number']))) {
    try {
      DocumentSerials.put(
        await withBusinessLedger(
          ref,
          scope,
          BusinessLedgerAction.readDebt,
          const [],
          (ledger, grant) => ledger.documentSerials(grant),
        ),
      );
    } catch (_) {}
  }
  final issued = now ?? DateTime.now();
  final bytes = await DebtStatementPdf.build(
    statement: DebtStatement(rows),
    suppliers: kind == DirectoryPartyKind.supplier,
    isAr: isAr,
    issuedOn: _day(issued),
    partyName: party == null ? null : (partyName ?? ''),
    dateFrom: dateFrom,
    dateTo: dateTo,
    business: BranchScope.branchName,
    currencyLabel: debtCurrencyLabel,
    documentNumber: shortDocumentNumber,
  );
  final dir = await Directory.systemTemp.createTemp('debt_report');
  final side = party != null ? 'party' : '${kind.name}s';
  final file = File(
    '${dir.path}/fyona_debts_${side}_${_day(issued).replaceAll('-', '')}.pdf',
  );
  await file.writeAsBytes(bytes);
  return file;
}

/// «التقارير» of the debts section: asks for the period, then offers the PDF
/// (open / share / save). [party] null = everyone on that side.
Future<void> openDebtReport(
  BuildContext context,
  DirectoryPartyKind kind, {
  DirectoryPartyReference? party,
  String? partyName,
}) async {
  final file = await showFySheet<File>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) =>
        _DebtReportSheet(kind: kind, party: party, partyName: partyName),
  );
  if (file == null || !context.mounted) return;
  await StorageUtil.showPdfOptions(context, file, file.path.split('/').last);
}

class _DebtReportSheet extends ConsumerStatefulWidget {
  const _DebtReportSheet({required this.kind, this.party, this.partyName});
  final DirectoryPartyKind kind;
  final DirectoryPartyReference? party;
  final String? partyName;
  @override
  ConsumerState<_DebtReportSheet> createState() => _DebtReportSheetState();
}

class _DebtReportSheetState extends ConsumerState<_DebtReportSheet> {
  String _period = 'all';
  DateTime? _from, _to;
  bool _busy = false;
  String? _note;

  Future<void> _create() async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final scope = ref.read(businessLocalLedgerScopeProvider);
    if (scope == null) return;
    setState(() {
      _busy = true;
      _note = null;
    });
    try {
      final period = debtReportPeriod(_period, _from, _to);
      final file = await buildDebtReportFile(
        ref,
        scope,
        widget.kind,
        isAr: l10n.locale.languageCode != 'en',
        party: widget.party,
        partyName: widget.partyName,
        dateFrom: period.from,
        dateTo: period.to,
      );
      if (!mounted) return;
      if (file == null) {
        setState(() {
          _busy = false;
          _note = l10n.translate('debtReportEmpty');
        });
        return;
      }
      Navigator.of(context).pop(file);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _note = l10n.translate('errorOccurred');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final supplier = widget.kind == DirectoryPartyKind.supplier;
    final single = widget.party != null;
    final title = single
        ? l10n.translate(
            'debtReportTitleParty',
            params: {'name': widget.partyName ?? ''},
          )
        : l10n.translate(
            supplier ? 'debtReportTitleSuppliers' : 'debtReportTitleCustomers',
          );
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          14,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.textDisabled,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                const DebtIcon(Icons.picture_as_pdf_outlined, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: DebtStyle.text(context, size: 16, bold: true),
                      ),
                      Text(
                        l10n.translate('debtReportHint'),
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 11.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Text(
              l10n.translate('debtReportPeriod'),
              style: DebtStyle.text(context, size: 13, bold: true),
            ),
            const SizedBox(height: 10),
            DebtPeriodFilter(
              key: const ValueKey('debt-report-period'),
              period: _period,
              from: _from,
              to: _to,
              labels: {
                'all': l10n.translate('debtReportAll'),
                'month': l10n.translate('debtFiltersMonth'),
                'range': l10n.translate('debtReportRange'),
              },
              onChanged: (p, f, t) => setState(() {
                _period = p;
                _from = f;
                _to = t;
                _note = null;
              }),
            ),
            if (_period == 'range' && _from != null && _to != null) ...[
              const SizedBox(height: 10),
              Text(
                l10n.translate(
                  'debtReportRangeValue',
                  params: {'from': _day(_from!), 'to': _day(_to!)},
                ),
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: DebtStyle.readableRed(context),
                ),
              ),
            ],
            if (_note != null) ...[
              const SizedBox(height: 12),
              Text(
                _note!,
                key: const ValueKey('debt-report-note'),
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.danger,
                ),
              ),
            ],
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const ValueKey('debt-report-create'),
                style: FilledButton.styleFrom(
                  backgroundColor: DebtStyle.red,
                  minimumSize: const Size(0, 52),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _busy ? null : _create,
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.description_outlined, size: 20),
                label: Text(
                  l10n.translate('debtReportCreate'),
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The «التقارير» pill on a red debts card (white on the gradient).
class DebtReportButton extends StatelessWidget {
  const DebtReportButton({super.key, required this.onTap, this.label});
  final VoidCallback onTap;

  /// Null draws the icon alone (tight cards), with the word as a tooltip.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final word = AppLocalizations.of(context).translate('debtReportButton');
    return Tooltip(
      message: word,
      child: Material(
        color: Colors.white.withAlpha(30),
        shape: StadiumBorder(side: BorderSide(color: Colors.white.withAlpha(60))),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: label == null ? 8 : 12,
              vertical: 8,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.picture_as_pdf_outlined,
                  size: 18,
                  color: Colors.white,
                ),
                if (label != null) ...[
                  const SizedBox(width: 6),
                  Text(
                    label!,
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The party's own «تقرير ديون العميل / المورد» row on its page — the same
/// shape as the «سجل العمليات» row beside it.
class DebtReportTile extends StatelessWidget {
  const DebtReportTile({super.key, required this.supplier, required this.onTap});
  final bool supplier;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Material(
      color: DebtStyle.surface(context),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          height: 60,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: DebtStyle.border(context)),
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: DebtStyle.pink,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: const Icon(
                  Icons.picture_as_pdf_outlined,
                  color: DebtStyle.red,
                  size: 21,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  l10n.translate(
                    supplier
                        ? 'debtReportPartySupplier'
                        : 'debtReportPartyCustomer',
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DebtStyle.text(context, size: 14, bold: true),
                ),
              ),
              Text(
                'PDF',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: DebtStyle.readableRed(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
