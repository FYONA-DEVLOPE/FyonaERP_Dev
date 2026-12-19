// Owner round 19-12: small rules that each fixed one of the owner's items.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/import/import_source.dart';
import 'package:fyona_flutter/core/utils/currency_formatter.dart';
import 'package:fyona_flutter/features/auth/auth2/widgets/phone_field.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_database.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_party.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_scope.dart';
import 'package:fyona_flutter/features/employees/data/employee_permissions.dart';
import 'package:fyona_flutter/features/invoices/data/invoice_design_models.dart';
import 'package:uuid/uuid.dart';

import 'support/directory_test_keys.dart';

String _id() => const Uuid().v4();

void main() {
  test('a sheet that starts with a title row is read from its real header row', () async {
    final dir = await Directory.systemTemp.createTemp('fyona-title-row-');
    addTearDown(() => dir.delete(recursive: true));
    final f = File('${dir.path}/customers.csv')
      ..writeAsStringSync('العملاء | 3 سجل,,,\n\nالاسم,الجوال,الرصيد,العملة\nأحمد,0501,100,ريال يمني جديد\nسالم,0502,0,ريال يمني جديد\nخالد,0503,7,ريال يمني جديد\n');
    final t = (await readImportFile(f)).single;
    expect(t.columns, ['الاسم', 'الجوال', 'الرصيد', 'العملة']);
    final rows = await t.rows().toList();
    expect(rows.length, 3);
    expect(rows.first.first, 'أحمد');
  });

  test('a signature or stamp never resized gets the clear size; a chosen size is kept', () {
    final old = InvoiceDesignPreset.fromJson({'templateId': 'paper', 'sigW': 0.32, 'stampW': 0.28});
    expect(old.sigW, 1.0);
    expect(old.stampW, 1.0);
    final chosen = InvoiceDesignPreset.fromJson({'templateId': 'paper', 'sigW': 0.6, 'stampW': 1.8});
    expect(chosen.sigW, 0.6);
    expect(chosen.stampW, 1.8);
    expect(InvoiceDesignPreset.fromJson(chosen.toJson()).stampW, 1.8);
    expect(const InvoiceDesignPreset(templateId: 'paper').signatureBoxScale, 1.0,
        reason: 'no picture: the boxes keep their usual height');
  });

  test('Israel is in no list of countries or currencies; Palestine is', () {
    expect(kAllCountries.any((c) => c.countryCode == 'IL'), isFalse);
    expect(kAllCountries.any((c) => c.countryCode == 'PS'), isTrue);
    expect(currencySymbols.containsKey('ILS'), isFalse);
  });

  test('permissions with no screen behind them are not offered', () {
    expect(employeePermissionHidden, containsAll(['sales.delete', 'purchases.delete']));
  });

  test('the customers page can read more than the first 20 cards', () async {
    final root = await Directory.systemTemp.createTemp('fyona-many-cards-');
    addTearDown(() => root.delete(recursive: true));
    const kind = DirectoryPartyKind.customer;
    final w = DirectoryWorkspace(server: 'http://localhost:18083/api/v1', accountId: _id(), organizationId: _id());
    final scope = DirectoryAccess(workspace: w, branchId: _id(), readable: {kind}, writable: {kind});
    final db = await DirectoryDatabase.open(root: root, workspace: w, keys: FixtureDirectoryKeys());
    for (var i = 0; i < 95; i++) {
      await db.create(scope, kind, name: 'عميل $i');
    }
    expect((await db.search(scope, kind, '')).length, 20, reason: 'a picker still gets its short list');
    expect((await db.search(scope, kind, '', limit: 80)).length, 80);
    expect((await db.search(scope, kind, '', limit: 240)).length, 95);
    await db.close();
  });
}
