// Accounting audit (owner 25-12): the «إضافة دخل» sheet lists «رأس مال»,
// «استثمار» and «تمويل» among its sources. Money the owner or a lender puts
// into the business is not operating income: the report counted it in
// «دخل حساباتك» and in «كم ربحت؟» (a shop with 275 of sales showed a profit of
// 24,712 after a 25,000 capital deposit).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_database.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_scope.dart';
import 'package:fyona_flutter/features/core_business/domain/funding_deposit.dart';
import 'package:uuid/uuid.dart';

import 'support/directory_test_keys.dart';

String _id() => const Uuid().v4();

void main() {
  test('what marks a deposit as funding', () {
    for (final note in ['رأس مال — دخل', 'رأس مال', 'راس مال - من المالك', 'استثمار — Income', 'تمويل — قرض البنك', '  رأس المال — دخل']) {
      expect(isFundingDeposit(note), isTrue, reason: note);
    }
    for (final note in ['دخل إضافي — دخل', 'عمولة', 'إيداع', 'خدمات — دخل', 'بيع رأس مال الشركة القديمة', null, '', 'تمويله جيد']) {
      expect(isFundingDeposit(note), isFalse, reason: '$note');
    }
    expect(fundingDepositNote('رأس مال', 'من المالك'), 'رأس مال — من المالك');
    expect(fundingDepositNote('دخل إضافي', 'من المالك'), 'من المالك', reason: 'other sources keep the note as typed');
    expect(fundingDepositNote('تمويل', ''), isNull);
  });

  test('capital, investment and financing put into an account are not income and not profit', () async {
    final root = await Directory.systemTemp.createTemp('fyona-funding-');
    addTearDown(() => root.delete(recursive: true));
    final workspace = DirectoryWorkspace(server: 'https://funding.fixture.test/api/v1', accountId: _id(), organizationId: _id());
    final here = DirectoryAccess(
      workspace: workspace, branchId: _id(), financialCutover: true,
      readable: DirectoryPartyKind.values.toSet(), writable: DirectoryPartyKind.values.toSet(),
    );
    final local = BusinessLedgerAccess(here, BusinessLedgerAction.values.toSet());
    final db = await DirectoryDatabase.open(root: root, workspace: workspace, keys: FixtureDirectoryKeys());
    addTearDown(() => db.close());
    final bank = _id(), second = _id();
    await db.ledger.createAccount(local, commandId: bank, bankName: 'الصندوق', accountName: 'الرئيسي', accountNumber: '1001', currency: 'SAR', openingMinor: 100000);
    await db.ledger.createAccount(local, commandId: second, bankName: 'البنك', accountName: 'جاري', accountNumber: '1002', currency: 'SAR');
    Future<void> put(int minor, String note) =>
        db.ledger.move(local, commandId: _id(), accountId: bank, amountMinor: minor, withdraw: false, description: note);
    await put(2500000, 'رأس مال — دخل');            // 25,000 capital
    await put(500000, 'استثمار — من الشريك');        // 5,000 investment
    await put(300000, 'تمويل — دخل');               // 3,000 loan
    await put(40000, 'عمولة — دخل');                // 400 real other income
    await put(10000, 'دخل إضافي — دخل');            // 100 real other income
    await db.ledger.move(local, commandId: _id(), accountId: bank, amountMinor: 35000, withdraw: true, description: 'إيجار', expenseCategory: 'إيجار');
    await db.ledger.move(local, commandId: _id(), accountId: bank, amountMinor: 20000, withdraw: true, description: 'سحب شخصي');
    await db.ledger.transfer(local, commandId: _id(), fromId: bank, toId: second, amountMinor: 70000);

    final day = DateTime.now().toUtc().toIso8601String().split('T').first;
    for (final home in [true, false]) {
      final r = await db.ledger.overviewReport(local, currency: 'SAR', from: day, to: day, home: home);
      final box = home ? r['kpis'] as Map : r;
      expect(box['income']['total'], '500.00', reason: 'home=$home: only the commission and the extra income');
      expect(box[home ? 'spent' : 'expenses']['total'], '350.00', reason: 'home=$home: the rent; a plain withdrawal is not an expense');
      // no sales here: profit = other income − expenses. The opening balance,
      // the capital, the investment, the loan and the transfer between the
      // shop's own accounts change no profit.
      expect(box['profit']['total'], '150.00', reason: 'home=$home');
    }
    // The money itself is all there: 1,000 + 25,000 + 5,000 + 3,000 + 500 − 350 − 200 − 700 (moved to the other account).
    final accounts = await db.ledger.accounts(local);
    int minor(String id) => accounts.firstWhere((a) => a['id'] == id)['balance_minor'] as int;
    expect(minor(bank), 3325000);
    expect(minor(second), 70000);
  });
}
