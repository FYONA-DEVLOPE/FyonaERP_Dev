import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/localization/app_localizations.dart';
import 'package:fyona_flutter/features/ai/domain/agent/business_sara_guard.dart';
import 'package:fyona_flutter/features/ai/domain/agent/chat_persistence.dart';
import 'package:fyona_flutter/features/ai/domain/agent/confirmation_handler.dart';
import 'package:fyona_flutter/features/ai/domain/agent/sara_operation.dart';
import 'package:fyona_flutter/features/ai/domain/agent/tool_registry.dart';
import 'package:fyona_flutter/features/ai/presentation/widgets/sara_operation_card.dart';
import 'package:fyona_flutter/features/ai/presentation/widgets/sara_premium.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_database.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Path extends PathProviderPlatform {
  _Path(this.dir);
  final Directory dir;
  @override
  Future<String?> getApplicationDocumentsPath() async => dir.path;
  @override
  Future<String?> getTemporaryPath() async => dir.path;
  @override
  Future<String?> getApplicationSupportPath() async => dir.path;
}

/// Owner 25-12c: Sara may do what the user may, never more, and everything
/// she does is one message that moves from asked to done.
void main() {
  const enabled = {'SAR', 'USD', 'YER_OLD', 'YER_NEW'};
  final accounts = [
    {'id': 'a1', 'bank_name': 'الراجحي', 'currency': 'SAR', 'account_type': 'checking'},
    {'id': 'a2', 'bank_name': 'الراجحي', 'currency': 'EGP', 'account_type': 'checking'},
  ];
  SaraRefusal? rule(String method, String path, Map<String, dynamic> body) =>
      saraBusinessRules(method: method, path: path, body: body, enabled: enabled, accounts: accounts);

  test('one account per bank, currency and type — checking once, savings once', () {
    final again = rule('POST', '/banking/accounts', {'bank_name': 'بنك راجحي', 'currency': 'sar'});
    expect(again!.code, 'DUPLICATE_ACCOUNT');
    expect(again.ar, allOf(contains('الراجحي'), contains('جاري'), contains('ريال سعودي')));
    final body = {'bank_name': 'راجحي', 'currency': 'SAR', 'account_type': 'savings'};
    expect(rule('POST', '/banking/accounts', body), isNull);
    expect(body['bank_name'], 'الراجحي', reason: 'the same bank is not written twice in two spellings');
    expect(rule('POST', '/banking/accounts', {'bank_name': 'الكريمي', 'currency': 'SAR'}), isNull);
    expect(rule('PUT', '/banking/accounts/a1', {'bank_name': 'الراجحي'}), isNull, reason: 'an account is not its own duplicate');
  });

  test('a currency that is not enabled is refused, in the body and behind an account', () {
    for (final op in [
      rule('POST', '/banking/accounts', {'bank_name': 'جيب', 'currency': 'EGP'}),
      rule('POST', '/invoices/issue-sale', {'lines': [{'price': 1, 'currency': 'EGP'}]}),
      rule('POST', '/banking/transfer', {'from_account_id': 'a1', 'to_account_id': 'a2'}),
      rule('POST', '/banking/accounts/a2/deposit', {'amount': 5}),
    ]) {
      expect(op!.code, 'CURRENCY_NOT_ENABLED');
      expect(op.ar, allOf(contains('جنيه مصري'), contains('تخصيص العملات')));
    }
    expect(rule('PUT', '/business/project-settings', {'enabled_currencies': ['EGP']}), isNull);
    expect(rule('DELETE', '/banking/accounts/a2', {}), isNull, reason: 'he may always delete what is there');
  });

  test('a refusal always has words of its own', () {
    for (final problem in BusinessLedgerProblem.values) {
      final why = saraReason(BusinessLedgerError(problem));
      expect(why.ar, matches(RegExp('[ء-ي]')));
      expect(why.ar + why.en, isNot(contains('Instance of')));
    }
    expect(saraReason(Object()).ar, isNot(contains('Instance of')));
    expect(saraReason(StateError('اختر حسابًا أولًا')).ar, 'اختر حسابًا أولًا');
  });

  test('only sensitive operations ask first', () {
    bool asks(String tool, [Map<String, dynamic> p = const {}]) =>
        ConfirmationHandler.requiresConfirmation(AgentToolRegistry.findByName(tool)!, p);
    for (final t in ['create_transaction', 'create_transfer', 'delete_bank_account', 'pay_debt', 'add_currency']) {
      expect(asks(t), isTrue, reason: t);
    }
    for (final t in ['create_bank_account', 'create_savings_goal', 'create_budget']) {
      expect(asks(t), isFalse, reason: t);
    }
    expect(asks('update_bank_account', {'account_id': '1', 'bank_name': 'جديد'}), isFalse);
    expect(asks('update_bank_account', {'account_id': '1', 'balance': 5}), isTrue);
  });

  test('the saved conversation is what he saw: same order, same ending', () async {
    final dir = await Directory.systemTemp.createTemp('sara_op');
    PathProviderPlatform.instance = _Path(dir);
    final now = DateTime.now();
    final store = ChatPersistence.instance;
    const running = SaraOperation(state: SaraOpState.running, title: 'إنشاء حساب بنكي', rows: [MapEntry('البنك', 'جيب')]);
    ChatPersistMessage m(String id, String text, [SaraOperation? op]) => ChatPersistMessage(id: id, text: text,
        role: op == null ? 'user' : 'operation', time: now, operation: op?.toJson());
    await store.saveMessages('k_business', [m('z', 'السؤال'), m('a', 'العملية', running)]);
    expect((await store.loadMessages('k_business')).map((e) => e.id), ['z', 'a'], reason: 'the answer never jumps above its question');
    await store.appendMessage('k_business', m('a', 'العملية', running.to(SaraOpState.done)), replace: true);
    final back = await store.loadMessages('k_business');
    expect(back.length, 2);
    final op = SaraOperation.fromJson(back.last.operation!, arabic: true);
    expect((op.state, op.title, op.rows.single.value), (SaraOpState.done, 'إنشاء حساب بنكي', 'جيب'));
    // What was still open when the app closed is never shown as live.
    expect(SaraOperation.fromJson(running.to(SaraOpState.review).toJson(), arabic: true).state, SaraOpState.cancelled);
    expect(SaraOperation.fromJson(running.toJson(), arabic: true).state, SaraOpState.unknown);
    await dir.delete(recursive: true);
  });

  Widget app(Widget child, {bool dark = false}) => MaterialApp(
      locale: const Locale('ar'),
      theme: ThemeData(brightness: dark ? Brightness.dark : Brightness.light),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: SingleChildScrollView(child: child)));

  testWidgets('one card moves from asked to running to done, in place', (t) async {
    await t.runAsync(() => AppLocalizations.delegate.load(const Locale('ar')));
    t.view.physicalSize = const Size(320, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var yes = 0;
    var op = const SaraOperation(state: SaraOpState.review, title: 'حذف حساب بنكي باسم طويل جدًا للتجربة على شاشة ضيقة', critical: true,
        rows: [MapEntry('البنك', 'مصرف الراجحي للاستثمار والتنمية'), MapEntry('العملة', 'ريال يمني قديم')]);
    Widget card() => app(SaraOperationCard(op: op, arabic: true, onConfirm: () => yes++, onCancel: () {}, stamp: '10:20 م'));
    await t.pumpWidget(card());
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('تحتاج تأكيدك'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('sara-op-confirm')));
    expect(yes, 1);
    op = op.to(SaraOpState.running);
    await t.pumpWidget(card());
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('جاري التنفيذ'), findsOneWidget);
    expect(find.byKey(const ValueKey('sara-op-confirm')), findsNothing);
    op = op.to(SaraOpState.done);
    await t.pumpWidget(card());
    await t.pumpAndSettle();
    expect(find.text('تم التنفيذ'), findsOneWidget);
    expect(find.text('جاري التنفيذ'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('her words are always the message\'s own', (t) async {
    await t.runAsync(() => AppLocalizations.delegate.load(const Locale('ar')));
    Widget reveal(String text) => app(SaraWordReveal(text: text, animate: false, direction: TextDirection.rtl, style: const TextStyle()));
    await t.pumpWidget(reveal('الرد الأول'));
    await t.pumpAndSettle();
    await t.pumpWidget(reveal('الرد الثاني'));
    await t.pumpAndSettle();
    expect(find.text('الرد الثاني'), findsOneWidget);
    expect(find.text('الرد الأول'), findsNothing);
  });

  test('the scene\'s moving key never sits on a message', () {
    final src = File('lib/shared/widgets/sara_chat_page.dart').readAsStringSync();
    expect('key: anchorKey'.allMatches(src).length, 1);
    expect(src, contains('SizedBox.expand(key: anchorKey)'));
    expect(src, isNot(contains('_messages.removeLast()')), reason: 'a message is replaced by its id, never by its place');
  });
}
