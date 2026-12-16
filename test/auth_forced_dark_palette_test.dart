import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/theme/app_colors.dart';

void main() {
  tearDown(() {
    AppColors.setForcedDark(false);
    AppColors.setLightMode(false);
  });

  test('on the sign-in screens the palette stays dark whoever sets the mode', () {
    AppColors.setLightMode(true); // the user works in the light theme
    expect(AppColors.isLightMode, isTrue);
    AppColors.setForcedDark(true); // signed out → the sign-in screen
    expect(AppColors.isLightMode, isFalse);
    // what turned the screen white on the iPhone: the section changes at
    // sign-out and the saved theme (light) is loaded again, with no rebuild
    AppColors.setLightMode(true);
    expect(AppColors.isLightMode, isFalse);
    expect(AppColors.background, isNot(AppColors.backgroundLight));
    // signed in again: the user's own theme is back at once
    AppColors.setForcedDark(false);
    expect(AppColors.isLightMode, isTrue);
  });
}
