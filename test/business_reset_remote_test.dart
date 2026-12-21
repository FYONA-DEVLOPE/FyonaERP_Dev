import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/security/device_identity.dart';
import 'package:fyona_flutter/features/branches/data/branch_scope.dart';
import 'package:fyona_flutter/features/core_business/presentation/providers/remote_business_reset.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Owner 06-12: a reset on one device empties every other device that has
/// the app open (any branch), says which device did it, and offers the
/// restart; the device that reset is never told about its own reset.
void main() {
  final shown = <BusinessResetNotice>[];

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    RemoteBusinessReset.resetForTest();
    DeviceKeyIdentity.cachedDeviceId = 'dev-me';
    shown.clear();
    onRemoteBusinessReset = (n) async => shown.add(n);
    await BranchScope.save(
        token: 'old-token', branchId: 'b-1', branchName: 'الفرع', allMode: false, organizationId: 'o-1');
  });

  tearDown(() => onRemoteBusinessReset = showRemoteBusinessResetNotice);

  test('the 409 of a stale branch token is read as a reset with its device', () {
    final n = BusinessResetNotice.fromError({
      'success': false,
      'detail': {
        'code': 'business_reset',
        'reset': {
          'reset_id': 'r-1',
          'device_id': 'dev-other',
          'device_name': 'S22 Ultra',
          'device_model': 'SM-S908U',
          'device_os': 'Android 15',
          'at': '2026-12-06T13:14:16+00:00',
        },
      },
    });
    expect(n, isNotNull);
    expect(n!.deviceName, 'S22 Ultra');
    expect(n.deviceModel, 'SM-S908U');
    expect(n.at, isNotNull);
    expect(BusinessResetNotice.fromError({'detail': {'code': 'other'}}), isNull);
    expect(BusinessResetNotice.fromError('text'), isNull);
  });

  test('another device: branch forgotten and the notice shown once', () async {
    const n = BusinessResetNotice(resetId: 'r-1', deviceId: 'dev-other', deviceName: 'S22');
    await RemoteBusinessReset.handle(n);
    await RemoteBusinessReset.handle(n); // the push and the 409 both arrive
    expect(shown.map((e) => e.deviceName), ['S22']);
    expect(BranchScope.token, isNull);
    expect(BranchScope.branchId, isNull);
  });

  test('this device reset: its own reset is ignored', () async {
    await RemoteBusinessReset.handle(const BusinessResetNotice(deviceId: 'dev-me'));
    expect(shown, isEmpty);
    expect(BranchScope.token, 'old-token');
    RemoteBusinessReset.selfResetting();
    await RemoteBusinessReset.handle(const BusinessResetNotice(deviceId: ''));
    expect(shown, isEmpty);
  });

  test('its own reset whose answer was lost is completed, a finished one ignored', () async {
    // Owner 15-12: «الخادم ما رد الحين», the account was reset, the phone
    // stayed un-reset and every request was refused from then on.
    const mine = BusinessResetNotice(resetId: 'r-lost', deviceId: 'dev-me');
    RemoteBusinessReset.selfResetting();
    await RemoteBusinessReset.handle(mine); // while the request is running
    expect(shown, isEmpty);
    RemoteBusinessReset.selfResetEnded(); // the request failed here
    await RemoteBusinessReset.handle(mine);
    expect(shown.single.resetId, 'r-lost');
    expect(BranchScope.token, isNull);

    RemoteBusinessReset.resetForTest();
    shown.clear();
    await BranchScope.save(
        token: 'new-token', branchId: 'b-2', branchName: 'الرئيسي', allMode: false, organizationId: 'o-1');
    await RemoteBusinessReset.markDone('r-done');
    await RemoteBusinessReset.handle(const BusinessResetNotice(resetId: 'r-done', deviceId: 'dev-me'));
    expect(shown, isEmpty);
    expect(BranchScope.token, 'new-token');
  });

  test('saved contexts of before the reset go, and one that returns is dropped again', () async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString('branch_tokens_v1_u-1_["o-1","b-1",false]', '["s","old-token"]');
    await sp.setString('branch_access_v2_u-1', '[]');
    const n = BusinessResetNotice(resetId: 'r-2', deviceId: 'dev-other');
    await RemoteBusinessReset.handle(n);
    expect(sp.getKeys().where((k) => k.startsWith('branch_tokens_v1_') || k.startsWith('branch_access_v2_')), isEmpty);
    // Something re-selected the old branch: the next refusal clears it,
    // without a second notice.
    await BranchScope.save(
        token: 'old-token', branchId: 'b-1', branchName: 'الفرع', allMode: false, organizationId: 'o-1');
    await RemoteBusinessReset.handle(n);
    expect(BranchScope.token, isNull);
    expect(shown.length, 1);
  });

  testWidgets('the notice names the device and offers the restart', (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      home: Scaffold(
        body: BusinessResetDialog(
          notice: BusinessResetNotice(
            deviceName: 'S22 Ultra - AL-Qershi',
            deviceModel: 'SM-S908U',
            deviceOs: 'Android 15',
            at: DateTime(2026, 12, 6, 16, 14),
          ),
        ),
      ),
    ));
    expect(find.text('The Business account was reset'), findsOneWidget);
    expect(find.text('S22 Ultra - AL-Qershi'), findsOneWidget);
    expect(find.text('SM-S908U'), findsOneWidget);
    expect(find.text('Android 15'), findsOneWidget);
    expect(find.byKey(const Key('business_reset_restart')), findsOneWidget);
    expect(find.text('Restart the app'), findsOneWidget);
  });

  // Owner 21-12: the restart button looked cut on the phone.
  for (final scale in [1.0, 1.3, 1.6]) {
    testWidgets('the restart button shows whole — its words inside it, itself inside the notice (text x$scale)',
        (tester) async {
      tester.view.physicalSize = const Size(320, 568); // the smallest phone
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
            child: Directionality(textDirection: TextDirection.rtl, child: child!)),
        home: Scaffold(
          body: BusinessResetDialog(
            notice: BusinessResetNotice(
              deviceName: 'iPhone',
              deviceModel: 'iPhone14,2',
              deviceOs: 'iOS 26.0.1',
              at: DateTime(2026, 12, 21, 16, 38),
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull);
      final button = find.byKey(const Key('business_reset_restart'));
      await tester.ensureVisible(button);
      await tester.pump();
      final b = tester.getRect(button);
      final words = tester.getRect(find.text('إعادة تشغيل التطبيق'));
      final icon = tester.getRect(find.descendant(of: button, matching: find.byIcon(Icons.restart_alt_rounded)));
      final card = tester.getRect(find.byType(Material).first);
      expect(b.height, greaterThanOrEqualTo(54));
      // The words and the icon sit inside the button with room around them.
      for (final r in [words, icon]) {
        expect(r.top >= b.top + 4 && r.bottom <= b.bottom - 4, isTrue, reason: 'x$scale $r in $b');
        expect(r.left >= b.left + 8 && r.right <= b.right - 8, isTrue, reason: 'x$scale $r in $b');
      }
      // The whole button is inside the notice and the screen.
      expect(b.left >= 0 && b.right <= 320 && b.bottom <= 568, isTrue, reason: '$b');
      expect(card.contains(b.topLeft) && card.contains(b.bottomRight - const Offset(1, 1)), isTrue);
    });
  }
}
