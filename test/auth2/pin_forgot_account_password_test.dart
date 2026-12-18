import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/localization/app_localizations.dart';
import 'package:fyona_flutter/core/theme/app_theme.dart';
import 'package:fyona_flutter/features/auth/presentation/pages/pin_forgot_page.dart';
import 'package:fyona_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:fyona_flutter/features/auth/presentation/widgets/app_pin_pad.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/auth2_fakes.dart';
import '../test_utils.dart';

/// Owner 18-12: the app-lock code is forgotten AND the account password too
/// — «Forgot the account password?» inside the forgot-code page sends the
/// usual code to the account's phone, takes a new password and goes on to
/// the new lock code, without leaving the locked app.
void main() {
  setUpAll(() async {
    await ensureTestLocalization('en');
    await ensureTestLocalization('ar');
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  Future<Auth2Harness> open(WidgetTester tester, {String phone = '+967771234567'}) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    final h = Auth2Harness();
    final user = fakeAuthenticated(phone: phone).response.user;
    h.container = ProviderContainer(overrides: [
      ...h.overrides,
      authProvider.overrideWith((ref) => FakeAuthNotifier(
          ref, AuthState(status: AuthStatus.authenticated, user: phone.isEmpty ? user.copyWith(phone: '') : user))),
    ]);
    addTearDown(h.container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: h.container,
      child: MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.darkTheme,
        home: const PinForgotPage(),
      ),
    ));
    await pumpFor(tester);
    return h;
  }

  testWidgets('code to the account phone → new password → new lock code', (tester) async {
    final h = await open(tester);
    h.api.resetResult = fakeAuthenticated();
    await tester.tap(find.byKey(const Key('pin-forgot-account-password')));
    await pumpFor(tester);
    expect(h.api.last('passwordForgot').args['phone'], '+967771234567');

    await tester.enterText(find.byKey(const Key('otp_input')), '123456');
    await pumpFor(tester);
    await tester.enterText(find.byKey(const Key('pin-new-password')), 'NewSecret#1');
    await tester.enterText(find.byKey(const Key('pin-new-password-confirm')), 'NewSecret#1');
    await tester.tap(find.byKey(const Key('pin-new-password-save')));
    await pumpFor(tester);

    final reset = h.api.last('passwordReset');
    expect(reset.args['code'], '123456');
    expect(reset.args['password'], 'NewSecret#1');
    // This device keeps a session (the server closed all the others).
    expect(h.auth.completed, hasLength(1));
    expect(h.auth.lastPassword, 'NewSecret#1');
    // On to the new lock code.
    expect(find.byType(AppPinPad), findsOneWidget);
    await pumpFor(tester, const Duration(seconds: 5));
  });

  testWidgets('mismatching new passwords never reach the server', (tester) async {
    final h = await open(tester);
    await tester.tap(find.byKey(const Key('pin-forgot-account-password')));
    await pumpFor(tester);
    await tester.enterText(find.byKey(const Key('otp_input')), '123456');
    await pumpFor(tester);
    await tester.enterText(find.byKey(const Key('pin-new-password')), 'NewSecret#1');
    await tester.enterText(find.byKey(const Key('pin-new-password-confirm')), 'Other#12345');
    await tester.tap(find.byKey(const Key('pin-new-password-save')));
    await pumpFor(tester);
    expect(h.api.calls.where((c) => c.name == 'passwordReset'), isEmpty);
    expect(find.byType(AppPinPad), findsNothing);
  });
}
