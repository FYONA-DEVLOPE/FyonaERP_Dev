// Owner 19-12: «خصصت الفواتير وغيّرت أشكالها وما تغيّرت». The printing of a
// device-ledger branch kept the designs it had read before the change.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/features/branches/data/branch_scope.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_pilot.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_scope.dart';
import 'package:fyona_flutter/features/core_business/data/project_settings_api.dart';
import 'package:fyona_flutter/features/invoices/presentation/providers/invoice_design_provider.dart';
import 'package:fyona_flutter/shared/providers/current_user_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a saved design is what the next print reads, for every template', () async {
    SharedPreferences.setMockInitialValues({});
    const org = '0f683120-9e30-4876-ac15-6dd2decafaa6';
    const branch = 'da2e39ff-3990-4c16-863d-293fb902b93d';
    BranchScope.organizationId = org;
    BranchScope.branchId = branch;
    BranchScope.allMode = false;
    addTearDown(() {
      BranchScope.organizationId = null;
      BranchScope.branchId = null;
    });
    final scope = DirectoryAccess(
      workspace: DirectoryWorkspace(
        server: 'https://x.test/api/v1',
        accountId: 'b722efef-8a1c-4830-885b-3ad90492e837',
        organizationId: org,
      ),
      branchId: branch,
      readable: DirectoryPartyKind.values.toSet(),
      writable: DirectoryPartyKind.values.toSet(),
    );
    final container = ProviderContainer(overrides: [
      businessLocalLedgerScopeProvider.overrideWith((ref) => scope),
      projectSettingsProvider.overrideWith((ref) async => <String, dynamic>{}),
      currentUserProvider.overrideWithValue(null),
      projectSettingsApiProvider.overrideWithValue(_SlowServer()..answer.complete()),
    ]);
    addTearDown(container.dispose);
    // Another screen keeps the reader alive (the QR switch of the lists).
    container.listen(invoiceQrPrintedProvider, (_, __) {});
    final before = await container.read(localInvoiceDesignProvider(scope).future);
    expect(before, isEmpty);

    final notifier = container.read(invoiceDesignProvider.notifier);
    await notifier.load();
    for (final id in ['paper', 'thermal', 'thermal58', 'return_paper', 'return_thermal', 'return_thermal58']) {
      await notifier.savePreset(notifier.getPreset(id).copyWith(
            primaryColor: 0xFF123456,
            notesText: 'ملاحظة $id',
            showQR: false,
          ));
      final printed = await container.read(localInvoiceDesignProvider(scope).future);
      expect(printed[id]?.primaryColor, 0xFF123456, reason: id);
      expect(printed[id]?.notesText, 'ملاحظة $id', reason: id);
    }
    expect(container.read(invoiceQrPrintedProvider), isFalse);
  });

  // Owner 19-12 (computer): «أضغط زر الحفظ وينحفظ متأخر جداً».
  test('saving does not wait for the server', () async {
    SharedPreferences.setMockInitialValues({});
    final server = _SlowServer();
    final container = ProviderContainer(overrides: [
      projectSettingsProvider.overrideWith((ref) async => <String, dynamic>{}),
      currentUserProvider.overrideWithValue(null),
      projectSettingsApiProvider.overrideWithValue(server),
    ]);
    addTearDown(container.dispose);
    final notifier = container.read(invoiceDesignProvider.notifier);
    await notifier.load();
    final watch = Stopwatch()..start();
    await notifier
        .savePreset(notifier.getPreset('paper').copyWith(brandName: 'متجري'))
        .timeout(const Duration(seconds: 2));
    expect(watch.elapsedMilliseconds, lessThan(1000));
    expect(notifier.getPreset('paper').brandName, 'متجري');
    expect(server.asked, 1, reason: 'the copy for the other devices is on its way');
    server.answer.complete();
    await notifier.sharedCopy;
  });
}

class _SlowServer implements ProjectSettingsApi {
  final answer = Completer<void>();
  var asked = 0;
  @override
  Future<void> save(Map<String, dynamic> patch) {
    asked++;
    return answer.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
