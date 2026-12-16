import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/bank_logos/bank_logo_engine.dart';
import 'package:fyona_flutter/core/bank_logos/bank_logo_widgets.dart';
import 'package:fyona_flutter/features/branches/data/branch_scope.dart';

class _Engine extends BankLogoEngine {
  final asked = <String>[];
  String? pictured;

  @override
  Future<void> ensure(String scope, String name, {Set<String> countries = const {}}) async => asked.add(name);

  @override
  BankLogoImage? imageOf(String scope, String name) =>
      name == pictured ? BankLogoImage.file(File('/nonexistent/logo.png')) : null;
}

/// Owner 16-12: «عندما اختار البنوك تظهر بدون ايقوناتها».
void main() {
  testWidgets('a bank in a list of choices shows its own logo; cash keeps the plain icon', (tester) async {
    BranchScope.organizationId = 'org';
    BranchScope.branchId = 'branch';
    final engine = _Engine()..pictured = 'الراجحي';
    await tester.pumpWidget(ProviderScope(
      overrides: [bankLogoEngineProvider.overrideWithValue(engine)],
      child: const MaterialApp(
        home: Column(children: [
          BizBankPickLogo(bankName: 'الراجحي', size: 42, fallback: Icon(Icons.account_balance_outlined, key: Key('plain-1'))),
          BizBankPickLogo(bankName: 'الكريمي', size: 42, fallback: Icon(Icons.account_balance_outlined, key: Key('plain-2'))),
          BizBankPickLogo(bankName: 'كاش', size: 42, fallback: Icon(Icons.account_balance_outlined, key: Key('plain-3'))),
        ]),
      ),
    ));
    await tester.pump();
    // Its logo, in the icon's place.
    expect(find.byKey(const ValueKey('bank-logo-الراجحي')), findsOneWidget);
    expect(find.byKey(const Key('plain-1')), findsNothing);
    // No logo known: the plain icon, and the logo is looked up.
    expect(find.byKey(const Key('plain-2')), findsOneWidget);
    // Cash is not a bank: never looked up.
    expect(find.byKey(const Key('plain-3')), findsOneWidget);
    expect(engine.asked, ['الراجحي', 'الكريمي']);
  });
}
