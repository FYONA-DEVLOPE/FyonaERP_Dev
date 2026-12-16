import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_database.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_party.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_scope.dart';
import 'package:fyona_flutter/features/core_business/data/local_ledger/business_debt_statement_model.dart';
import 'package:fyona_flutter/features/core_business/presentation/pdf/debt_statement_pdf.dart';
import 'package:fyona_flutter/features/core_business/presentation/widgets/debt_report_sheet.dart';
import 'package:uuid/uuid.dart';

import 'support/directory_test_keys.dart';

String _id() => const Uuid().v4();

DirectoryAccess _scope(DirectoryWorkspace workspace) => DirectoryAccess(
  workspace: workspace,
  branchId: _id(),
  financialCutover: true,
  readable: DirectoryPartyKind.values.toSet(),
  writable: DirectoryPartyKind.values.toSet(),
);

Map<String, Object?> _row(
  String party,
  String currency,
  int total,
  int paid, {
  String date = '2026-12-01',
  String? number,
}) => {
  'party_id': 'id-$party',
  'party': party,
  'id': _id(),
  'number': number ?? 'N-$party-$date',
  'invoice_date': date,
  'currency': currency,
  'total_minor': total,
  'paid_minor': paid,
  'remaining_minor': total - paid,
};

int _pages(List<int> bytes) =>
    RegExp(r'/Type\s*/Page\b').allMatches(latin1.decode(bytes)).length;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the ledger lists each side of one branch, by party and period', () async {
    final root = await Directory.systemTemp.createTemp('fyona-debt-statement-');
    addTearDown(() => root.delete(recursive: true));
    final workspace = DirectoryWorkspace(
      server: 'https://statement.fixture.test/api/v1',
      accountId: _id(),
      organizationId: _id(),
    );
    final db = await DirectoryDatabase.open(
      root: root,
      workspace: workspace,
      keys: FixtureDirectoryKeys(),
    );
    addTearDown(() => db.close());
    final scope = _scope(workspace), sibling = _scope(workspace);
    final access = BusinessLedgerAccess(
      scope,
      BusinessLedgerAction.values.toSet(),
    );
    final other = BusinessLedgerAccess(
      sibling,
      BusinessLedgerAction.values.toSet(),
    );
    final ledger = db.ledger;
    Future<String> opening(
      BusinessLedgerAccess where,
      DirectoryPartyKind kind,
      String name,
      int amount,
      String currency,
    ) async {
      final id = _id();
      await ledger.addPartyWithOpeningDebt(
        where,
        kind,
        commandId: id,
        name: name,
        amountMinor: amount,
        currency: currency,
      );
      return id;
    }

    final buyer = await opening(
      access, DirectoryPartyKind.customer, 'Buyer', 10000, 'SAR');
    await opening(access, DirectoryPartyKind.customer, 'Amal', 4200, 'USD');
    await opening(access, DirectoryPartyKind.supplier, 'Vendor', 9900, 'SAR');
    await opening(other, DirectoryPartyKind.customer, 'Elsewhere', 770000, 'SAR');
    final account = _id();
    await ledger.createAccount(
      access,
      commandId: account,
      bankName: 'Cash',
      accountName: 'SAR',
      accountNumber: '1',
      currency: 'SAR',
      openingMinor: 0,
    );
    final buyerRef = DirectoryPartyReference(
      scope: scope,
      kind: DirectoryPartyKind.customer,
      id: buyer,
    );
    await ledger.settle(
      access,
      buyerRef,
      commandId: _id(),
      accountId: account,
      amountMinor: 2500,
      currency: 'SAR',
    );

    final customers = DebtStatement(
      await ledger.debtStatement(access, DirectoryPartyKind.customer),
    );
    expect(customers.partyCount, 2);
    expect(customers.documentCount, 2);
    expect([for (final c in customers.currencies) c.code], ['SAR', 'USD']);
    final sar = customers.currencies.first;
    expect(sar.parties.single.name, 'Buyer');
    expect(DebtStatement.money(sar.total), '100.00');
    expect(DebtStatement.money(sar.paid), '25.00');
    expect(DebtStatement.money(sar.remaining), '75.00');
    expect(DebtStatement.money(customers.currencies.last.remaining), '42.00');

    final suppliers = DebtStatement(
      await ledger.debtStatement(access, DirectoryPartyKind.supplier),
    );
    expect(suppliers.currencies.single.parties.single.name, 'Vendor');
    expect(DebtStatement.money(suppliers.currencies.single.remaining), '99.00');

    final one = await ledger.debtStatement(
      access,
      DirectoryPartyKind.customer,
      party: buyerRef,
    );
    expect(one.map((r) => r['party']), ['Buyer']);

    final today = DateTime.now().toIso8601String().split('T').first;
    expect(
      await ledger.debtStatement(
        access,
        DirectoryPartyKind.customer,
        dateFrom: today,
        dateTo: today,
      ),
      hasLength(2),
    );
    expect(
      await ledger.debtStatement(
        access,
        DirectoryPartyKind.customer,
        dateFrom: '2001-01-01',
        dateTo: '2001-12-31',
      ),
      isEmpty,
    );
    expect(
      () => ledger.debtStatement(
        access,
        DirectoryPartyKind.customer,
        dateFrom: '2026-02-01',
        dateTo: '2026-01-01',
      ),
      throwsFormatException,
    );
    // Another kind's party, and a grant without the debt reader, are refused.
    expect(
      () => ledger.debtStatement(
        access,
        DirectoryPartyKind.supplier,
        party: buyerRef,
      ),
      throwsArgumentError,
    );
    expect(
      () => ledger.debtStatement(
        BusinessLedgerAccess(scope, {BusinessLedgerAction.readDebtReport}),
        DirectoryPartyKind.customer,
      ),
      throwsA(isA<DirectoryAccessDenied>()),
    );
  });

  test('the statement keeps currencies apart and adds exact totals', () {
    final statement = DebtStatement([
      _row('Amal', 'SAR', 150050, 50, date: '2026-11-03'),
      _row('Amal', 'SAR', 100000, 100000, date: '2026-12-09'),
      _row('Badr', 'SAR', 9999999999, 0),
      _row('Amal', 'YER', 70000, 20000),
    ]);
    expect(statement.partyCount, 2);
    expect(statement.documentCount, 4);
    final sar = statement.currencies.first;
    expect(sar.code, 'SAR');
    expect(sar.documents, 3);
    final amal = sar.parties.first;
    expect([amal.firstDate, amal.lastDate], ['2026-11-03', '2026-12-09']);
    expect(DebtStatement.money(amal.total), '2500.50');
    expect(DebtStatement.money(amal.paid), '1000.50');
    expect(DebtStatement.money(amal.remaining), '1500.00');
    expect(DebtStatementPdf.amount(sar.total), '100,002,500.49');
    expect(DebtStatementPdf.amount(BigInt.from(-123456)), '-1,234.56');
    expect(DebtStatementPdf.amount(BigInt.from(5)), '0.05');
    expect(DebtStatement(const []).isEmpty, isTrue);
  });

  test('the report period is everything, this month, or two days', () {
    final now = DateTime(2026, 2, 14);
    expect(debtReportPeriod('all', null, null, now: now), (from: null, to: null));
    expect(
      debtReportPeriod('month', null, null, now: now),
      (from: '2026-02-01', to: '2026-02-28'),
    );
    expect(
      debtReportPeriod('range', DateTime(2025, 12, 30), DateTime(2026, 1, 5)),
      (from: '2025-12-30', to: '2026-01-05'),
    );
    expect(debtReportPeriod('range', null, null), (from: null, to: null));
  });

  test('the PDF is drawn in Arabic and English, for everyone and for one', () async {
    final rows = [
      for (var i = 0; i < 140; i++)
        _row('عميل رقم $i', i.isEven ? 'SAR' : 'YER', 100000 + i, i * 10),
    ];
    for (final isAr in [true, false]) {
      final all = await DebtStatementPdf.build(
        statement: DebtStatement(rows),
        suppliers: false,
        isAr: isAr,
        issuedOn: '2026-12-16',
        dateFrom: '2026-12-01',
        dateTo: '2026-12-31',
        business: 'الفرع الرئيسي',
        currencyLabel: (c) => c == 'SAR' ? 'ريال سعودي' : c,
      );
      expect(String.fromCharCodes(all.take(4)), '%PDF');
      expect(_pages(all), greaterThan(2), reason: '140 people need pages');
      final one = await DebtStatementPdf.build(
        statement: DebtStatement([
          _row('Vendor', 'USD', 5000, 0, number: 'PUR-1'),
          _row('Vendor', 'USD', 7000, 7000, number: 'PUR-2'),
          _row('Vendor', 'USD', 9000, 100, number: 'PUR-3'),
        ]),
        suppliers: true,
        isAr: isAr,
        issuedOn: '2026-12-16',
        partyName: 'Vendor',
        documentNumber: (n) => '#$n',
      );
      expect(_pages(one), 1);
      final empty = await DebtStatementPdf.build(
        statement: DebtStatement(const []),
        suppliers: true,
        isAr: isAr,
        issuedOn: '2026-12-16',
      );
      expect(_pages(empty), 1);
    }
  });
}
