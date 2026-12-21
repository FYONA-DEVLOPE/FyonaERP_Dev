import 'dart:math' as math;
import 'core/desktop/desk_keys.dart';
import 'package:fyona_flutter/core/desktop/desk_intro.dart';
import 'package:fyona_flutter/core/backup/presentation/operation_motion.dart' show playMotionSound;
import 'package:fyona_flutter/core/desktop/desktop_edition.dart';
import 'package:fyona_flutter/core/desktop/desktop_frame.dart' show DeskContentFrame, DeskScrollBehavior;
import 'features/core_business/presentation/providers/remote_business_reset.dart';
import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart' show GestureBinding, PointerDownEvent, PointerEvent;
import 'package:flutter/rendering.dart' show RenderBox, RenderRepaintBoundary;
import 'features/gold/presentation/gold_alerts.dart';
import 'features/gold/gold_feature.dart';
import 'core/router/shell_keys.dart';
import 'core/update/update_gate.dart';
import 'features/auth/auth2/security/approval_coordinator.dart';
import 'package:flutter/material.dart';
import 'core/services/currency/currency_engine.dart';
import 'shared/widgets/premium_switch_transition.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_theme.dart';
import 'core/help/information_clicker.dart';
import 'shared/widgets/language_transition_overlay.dart';
import 'core/localization/app_localizations.dart';
import 'core/network/session_timeout_provider.dart';
import 'core/utils/currency_formatter.dart';
import 'core/services/currency/money_format_service.dart';
import 'features/auth/presentation/providers/auth_provider.dart';
import 'features/auth/presentation/pages/session_lock_screen.dart';
import 'shared/providers/theme_provider.dart';
import 'shared/providers/locale_provider.dart';
import 'shared/providers/current_user_provider.dart';
import 'core/services/section_scope.dart';
import 'shared/widgets/theme_cloud_overlay.dart';
import 'shared/widgets/theme_reveal_overlay.dart';
import 'shared/widgets/theme_smoke_overlay.dart';
import 'shared/services/notification_service.dart';
import 'shared/services/notification_router.dart';
import 'features/personal/services/recurring_reminder_service.dart';
import 'core/services/fcm_service.dart';
import 'features/subscription/domain/section_access.dart';
import 'features/branches/data/branch_api.dart';
import 'features/branches/data/branch_epoch.dart';
import 'features/branches/data/branch_scope.dart';
import 'core/router/route_names.dart';
import 'features/subscription/presentation/providers/subscription_providers.dart';
import 'features/personal/presentation/providers/merchant_unread_provider.dart';
import 'features/employees/presentation/widgets/employee_presence_host.dart';
import 'features/auth/presentation/auth_forced_dark.dart';

class FYONAApp extends ConsumerWidget {
  const FYONAApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final locale = ref.watch(localeProvider);
    final router = ref.watch(goRouterProvider);
    AppColors.setLightMode(themeMode == ThemeMode.light);
    // A reset on another device empties this phone's Business copy.
    RemoteBusinessReset.bind(<T>(ProviderListenable<T> p) => ref.read(p));

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) {
        ref.read(sessionTimeoutProvider.notifier).recordActivity();
      },
      // The sign-in flow is always dark: swap only the EFFECTIVE mode while
      // a login-flow route is on screen; the saved preference is untouched.
      child: ValueListenableBuilder<bool>(
        valueListenable: AuthForcedDark.listenable(router),
        builder: (_, forceDark, _) {
        final effectiveMode = forceDark ? ThemeMode.dark : themeMode;
        // The user's own mode; the sign-in flow's dark is held by the
        // palette itself (AppColors.setForcedDark, set by the route).
        AppColors.setForcedDark(forceDark);
        AppColors.setLightMode(themeMode == ThemeMode.light);
        return ValueListenableBuilder<int>(
        valueListenable: moneyFormatRevision,
        builder: (_, __, ___) => MaterialApp.router(
        title: 'FYONA ERP',
        debugShowCheckedModeBanner: false,
        themeMode: effectiveMode,
        // The change of theme is shown by _ThemeTransitionOverlay; letting
        // the framework also blend the two themes rebuilt the whole app on
        // every frame for 200 ms (owner 16-12: slow and heavy on computers).
        themeAnimationDuration: Duration.zero,
        scrollBehavior: DesktopEdition.enabled ? const DeskScrollBehavior() : null,
        // Computer edition (owner 11-12): buttons sized to their content
        // (the phone theme stretches them across the screen) — also in
        // dialogs and sheets, which sit above the desktop frame.
        theme: DesktopEdition.enabled ? DeskContentFrame.theme(AppTheme.lightTheme) : AppTheme.lightTheme,
        darkTheme: DesktopEdition.enabled ? DeskContentFrame.theme(AppTheme.darkTheme) : AppTheme.darkTheme,
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => DeskFit(child: DeskEnterSubmit(child: DeskIntroGate(child: _AppLockOverlay(
           child: EmployeePresenceHost(child: PremiumSwitchHost(child: _ThemeTransitionOverlay(
            child: InformationClickerOverlay(
              child: LanguageTransitionOverlay(
                // Remount the whole navigation subtree the same frame the
                // theme switches (under the smoke) so header, content and
                // bottom bar all repaint synchronously — no 1-2s lag.
                // The overlay itself sits ABOVE this key, so the smoke keeps
                // playing without restarting.
                // Keyed on the EFFECTIVE mode: entering the always-dark
                // sign-in flow (login, OTP / verification, reset) remounts it
                // dark at once — the static AppColors palette is re-read.
                child: KeyedSubtree(
                  key: ValueKey('nav_${effectiveMode == ThemeMode.light ? 'light' : 'dark'}'),
                  child: child ?? const SizedBox.shrink(),
                ),
              ),
            ),
           ))),
        )))),
        routerConfig: router,
      ));
        },
      ),
    );
  }
}

/// Theme change (owner 13-12): the old theme is drawn away into the new one
/// by a rising bank of clouds, with a soft sound, on every edition.
///
/// The screen is photographed in the old theme, the new theme is applied
/// underneath that still picture (so the heavy repaint of the whole app is
/// never seen and never costs the motion a frame), and only then the clouds
/// open the picture onto the new theme. Where no picture can be taken the
/// earlier smoke plays instead.
class _ThemeTransitionOverlay extends ConsumerStatefulWidget {
  final Widget child;
  const _ThemeTransitionOverlay({required this.child});

  @override
  ConsumerState<_ThemeTransitionOverlay> createState() =>
      _ThemeTransitionOverlayState();
}

class _ThemeTransitionOverlayState
    extends ConsumerState<_ThemeTransitionOverlay>
    with SingleTickerProviderStateMixin {
  final _screen = GlobalKey();
  // Phones (owner 16-12, again): the rising bank of clouds, exactly as it
  // was, with its own sound. The computer keeps its quick, light circle.
  static const _clouds = Duration(milliseconds: 1150);
  late final AnimationController _reveal = AnimationController(
      vsync: this,
      duration: DesktopEdition.enabled ? const Duration(milliseconds: 460) : _clouds);

  /// Where the screen was last pressed: the new theme opens from there.
  Offset? _pressed;
  void _notePress(PointerEvent e) {
    if (e is PointerDownEvent) _pressed = e.position;
  }

  @override
  void initState() {
    super.initState();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_notePress);
  }
  Timer? _fallbackTimer;
  ThemeMode? _running;
  ui.Image? _shot;
  bool _smoke = false;
  bool _applied = false;

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_notePress);
    _fallbackTimer?.cancel();
    _reveal.dispose();
    _shot?.dispose();
    super.dispose();
  }

  Future<void> _applyThemeNow(ThemeMode target) async {
    if (_applied) return;
    _applied = true;
    try {
      await ref.read(themeModeProvider.notifier).applyTheme(target);
    } catch (_) {}
  }

  void _clearTransition() {
    if (_running == null) return;
    _running = null;
    _fallbackTimer?.cancel();
    _reveal.stop();
    final shot = _shot;
    _shot = null;
    _smoke = false;
    // Released after the frame that stops drawing it.
    WidgetsBinding.instance.addPostFrameCallback((_) => shot?.dispose());
    try {
      ref.read(themeTransitionProvider.notifier).state = null;
    } catch (_) {}
    if (mounted) setState(() {});
  }

  Future<ui.Image?> _photograph() async {
    // Widget tests run on a fake clock where a picture never completes.
    if (_underTest) return null;
    try {
      final box = _screen.currentContext?.findRenderObject();
      if (box is! RenderRepaintBoundary || !box.hasSize || box.size.isEmpty) {
        return null;
      }
      var ratio = View.of(context).devicePixelRatio.clamp(1.0, 3.0);
      if (DesktopEdition.enabled) {
        // Computer: a large window is photographed at no more than about
        // two million points — taking and drawing a bigger picture is what
        // made weak machines stall.
        final points = box.size.width * box.size.height;
        ratio = math.min(ratio, math.sqrt(2.1e6 / points)).clamp(.5, 3.0);
      }
      return await box
          .toImage(pixelRatio: ratio)
          .timeout(const Duration(milliseconds: 600));
    } catch (_) {
      return null;
    }
  }

  Future<void> _start(ThemeMode target) async {
    if (_running == target) return;
    _running = target;
    _applied = false;
    _fallbackTimer?.cancel();
    // Safety net: whatever happens, the theme is applied and the overlay
    // leaves, so the button can never appear dead.
    _fallbackTimer = Timer(const Duration(milliseconds: 3200), () async {
      await _applyThemeNow(target);
      _clearTransition();
    });
    // The computer changes the theme silently (owner, 16-12); phones keep
    // their sound.
    if (!DesktopEdition.enabled) {
      unawaited(playMotionSound(
          target == ThemeMode.light
              ? 'audio/theme_to_light.wav'
              : 'audio/theme_to_dark.wav',
          volume: .5));
    }

    final shot = await _photograph();
    if (!mounted || _running != target) {
      shot?.dispose();
      return;
    }
    if (shot == null) {
      setState(() => _smoke = true);
      return;
    }
    _reveal.value = 0;
    setState(() => _shot = shot);
    // The still picture is on screen first; under it the app changes theme
    // and settles for two frames; then the circle opens, undisturbed.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || _running != target) return;
    await _applyThemeNow(target);
    for (var i = 0; i < 2; i++) {
      WidgetsBinding.instance.scheduleFrame();
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || _running != target) return;
    }
    try {
      await _reveal.forward(from: 0);
    } catch (_) {}
    if (mounted && _running == target) _clearTransition();
  }

  @override
  Widget build(BuildContext context) {
    final target = ref.watch(themeTransitionProvider);
    if (target != null && _running != target) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ref.read(themeTransitionProvider) == target) {
          unawaited(_start(target));
        }
      });
    }
    final shot = _shot;
    final toLight = (_running ?? target) == ThemeMode.light;
    // One fixed shape in every state: the app below never remounts because
    // a transition starts or ends.
    return Stack(
      fit: StackFit.passthrough,
      children: [
        RepaintBoundary(key: _screen, child: widget.child),
        if (shot != null)
          Positioned.fill(
            child: !DesktopEdition.enabled
                ? ThemeCloudOverlay(shot: shot, progress: _reveal, toLight: toLight)
                : Builder(builder: (context) {
              final box = context.findRenderObject();
              final at = _pressed;
              return ThemeRevealOverlay(
                shot: shot,
                progress: _reveal,
                toLight: toLight,
                origin: at != null && box is RenderBox && box.hasSize ? box.globalToLocal(at) : at,
              );
            }),
          )
        else if (_smoke && _running != null)
          Positioned.fill(
            child: IgnorePointer(
              child: ThemeSmokeOverlay(
                key: ValueKey('theme_smoke_$_running'),
                color: toLight ? Colors.white : const Color(0xFF131418),
                duration: const Duration(milliseconds: 900),
                onMidpoint: () => _applyThemeNow(_running ?? target!),
                onComplete: _clearTransition,
              ),
            ),
          ),
      ],
    );
  }
}

final bool _underTest = !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

/// Sits above the root navigator and pushes a non-dismissible lock route when
/// the session times out, keeping the underlying navigation state alive.
class _AppLockOverlay extends ConsumerStatefulWidget {
  final Widget child;
  const _AppLockOverlay({required this.child});

  @override
  ConsumerState<_AppLockOverlay> createState() => _AppLockOverlayState();
}

class _AppLockOverlayState extends ConsumerState<_AppLockOverlay>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    setCurrentLocale(ref.read(localeProvider).languageCode);
    MoneyFormatService.loadAll();
    // The computer stays open all day and never «comes back» like a phone:
    // it asks on a clock, so a required update published by the admin stops
    // an open copy within minutes (owner 12-12).
    // Phones ask on a clock too while the app is on screen (owner 18-12).
    _updateWatch = Timer.periodic(
        DesktopEdition.enabled ? kUpdateGateDesktopEvery : kUpdateGatePhoneEvery, (_) {
      if (!DesktopEdition.enabled &&
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      final nav = rootNavigatorKey.currentContext;
      if (nav != null) unawaited(runUpdateGate(nav, ref, resume: true));
    });
    // A Personal reminder (debt, recurring, Sara) tapped while the app was
    // left in Business opens in Personal — never the Business home.
    NotificationRouter.prepareSection = (route) async {
      final auth = ref.read(authProvider);
      if (!auth.isAuthenticated) return;
      final status = ref.read(subscriptionStatusProvider).valueOrNull;
      // Owner 09-12: a customer's / supplier's message tapped while the app
      // was left in Personal opens the store's conversation — the Business
      // route was sent back to the Personal home. Only into a Business this
      // account really has: its own, or the saved store it works in.
      if (route.routeMode == 'business') {
        if (auth.user?.preferredUsageMode == 'business') return;
        var allowed = status != null && hasSectionAccess(status, 'business');
        try {
          final branches = ref.read(branchApiProvider);
          if (await branches.savedSelectionUsable()) {
            allowed = true;
            if (BranchScope.organizationId != auth.user?.organizationId) {
              await BranchScope.setHasMembership(true);
            }
          }
        } catch (_) {}
        if (!allowed) return;
        ref.read(branchEpochProvider.notifier).state++;
        ref.read(activeSectionProvider.notifier).state = AppSection.business;
        await ref.read(authProvider.notifier).setUsageMode('business');
        return;
      }
      if (!route.startsWith('/personal')) return;
      if (auth.user?.preferredUsageMode != 'business') return;
      // Never into a section this account has no access to.
      if (status != null && !hasSectionAccess(status, 'personal')) return;
      ref.read(activeSectionProvider.notifier).state = AppSection.personal;
      await ref.read(authProvider.notifier).setUsageMode('personal');
    };
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      setCurrentLocale(ref.read(localeProvider).languageCode);
      // Session restored before the auth listener existed: watch approvals.
      try {
        if (ref.read(authProvider).isAuthenticated) {
          ref.read(approvalCoordinatorProvider).start();
        }
      } catch (_) {}
      // Deliver any notification tap that arrived before the navigator
      // existed (cold-start tap) now that the app is ready.
      try {
        ref.read(fcmServiceProvider).flushPendingNavigation();
      } catch (_) {}
      try {
        ref.read(notificationServiceProvider).flushPendingTaps();
      } catch (_) {}
      try {
        RecurringReminderService.flushPendingTaps();
      } catch (_) {}
      try {
        NotificationRouter.flushPending();
      } catch (_) {}
      // Cold-start safety net: keep retrying for a short window until the
      // splash/login finishes, then the queued tap opens its exact screen.
      for (final ms in [800, 1600, 3000, 5000, 8000, 12000, 20000, 30000]) {
        Future.delayed(Duration(milliseconds: ms), () {
          try {
            NotificationRouter.flushPending();
          } catch (_) {}
          try {
            ref.read(fcmServiceProvider).flushPendingNavigation();
          } catch (_) {}
          try {
            ref.read(notificationServiceProvider).flushPendingTaps();
          } catch (_) {}
        });
      }
      ref
          .read(sessionTimeoutProvider.notifier)
          .setAuthenticated(ref.read(authProvider).isAuthenticated);
      // Cold start with timeout protection ON: require PIN/biometric unlock
      // even though the idle timer just restarted (killing + reopening the
      // app must show the same lock screen as an idle timeout).
      try {
        if (ref.read(authProvider).isAuthenticated) {
          await ref
              .read(sessionTimeoutProvider.notifier)
              .lockIfProtected();
        }
      } catch (_) {}
    });
  }

  Timer? _updateWatch;

  @override
  void dispose() {
    _updateWatch?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    // A sign-in that could not be read while the phone was locked (the app
    // was started in the background) is read now: the account, not the login.
    try {
      ref.read(authProvider.notifier).retryUnreadSession();
    } catch (_) {}
    // Re-register the FCM token on every resume so pushes never silently
    // stop after a token rotation, reinstall or long background.
    try {
      ref.read(fcmServiceProvider).syncToken();
    } catch (_) {}
    // A plan changed while away (admin / payment on another device): the
    // profile behind the badge refreshes too, not only the status snapshot.
    try {
      if (ref.read(authProvider).isAuthenticated) {
        unawaited(ref.read(fcmServiceProvider).refreshSubscriptionState());
      }
    } catch (_) {}
    // A release published while the app sat in the background is offered
    // on return (throttled to every 30 min; a forced one is never snoozed).
    try {
      final nav = rootNavigatorKey.currentContext;
      if (nav != null) unawaited(runUpdateGate(nav, ref, resume: true));
    } catch (_) {}
    // Plan prices edited by the admin while away show without a restart.
    try {
      ref.invalidate(subscriptionPlansProvider);
    } catch (_) {}
    try {
      ref.invalidate(debtUnreadProvider('personal'));
      ref.invalidate(debtUnreadProvider('merchant'));
      ref.invalidate(chatUnreadProvider('personal'));
      ref.invalidate(chatUnreadProvider('merchant'));
    } catch (_) {}
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    setCurrentLocale(ref.watch(localeProvider).languageCode);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authProvider, (prev, next) {
      ref
          .read(sessionTimeoutProvider.notifier)
          .setAuthenticated(next.isAuthenticated);
      // Trusted-device sign-in approvals: watched only while signed in.
      if (next.isAuthenticated != (prev?.isAuthenticated ?? false)) {
        try {
          final approvals = ref.read(approvalCoordinatorProvider);
          next.isAuthenticated ? approvals.start() : approvals.stop();
        } catch (_) {}
      }
      if (next.isAuthenticated && !(prev?.isAuthenticated ?? false)) {
        unawaited(ref.read(currencyEngineProvider).load());
        // Login may finish after the cold-start retry window has elapsed.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !ref.read(authProvider).isAuthenticated) return;
          try {
            NotificationRouter.flushPending();
          } catch (_) {}
          try {
            ref.read(fcmServiceProvider).flushPendingNavigation();
          } catch (_) {}
          try {
            ref.read(notificationServiceProvider).flushPendingTaps();
          } catch (_) {}
        });
      }

      // Keep the section in sync with the usage mode (drives the per-section
      // preferences: theme, language, help clicker, money format, profile).
      ref.read(activeSectionProvider.notifier).state =
          sectionFromMode(next.user?.preferredUsageMode);

      final prevId = prev?.user?.id ?? '';
      final nextId = next.user?.id ?? '';
      if (prevId != nextId && nextId.isNotEmpty) {
        final section = ref.read(activeSectionProvider).name;
        MoneyFormatService.loadAll('$nextId-$section');
      }
    });

    if (ref.watch(authProvider.select((state) => state.isAuthenticated))) {
      ref.watch(currencyEngineProvider);
      // Gold Wallet alerts the user turned on (nothing runs while all off).
      if (kGoldFeatureEnabled) ref.watch(goldAlertRuntimeProvider);
    }

    // Preferences that are stored per section must re-apply when the usage
    // mode (section) changes: money format + locale.
    ref.listen<AppSection>(activeSectionProvider, (prev, next) {
      final id = ref.read(currentUserIdProvider);
      if (id.isNotEmpty) {
        MoneyFormatService.loadAll('$id-${next.name}');
      }
      setCurrentLocale(ref.read(localeProvider).languageCode);
    });

    // The lock is a layer over the whole app (not a pushed route), so
    // navigation underneath — splash → account entry → home — can never
    // remove or duplicate it, and unlocking reveals exactly where the user
    // was. Fingerprint success or the right PIN unlocks at once.
    // A tap that waited while the app was locked opens right after unlock.
    ref.listen<bool>(sessionTimeoutProvider.select((s) => s.locked), (was, now) {
      if (was == true && !now) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          try {
            NotificationRouter.flushPending();
          } catch (_) {}
        });
      }
    });
    final locked = ref.watch(sessionTimeoutProvider.select((s) => s.locked));
    return Stack(
      children: [
        Positioned.fill(
          child: ExcludeFocus(
            excluding: locked,
            child: IgnorePointer(ignoring: locked, child: widget.child),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            ignoring: !locked,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: locked
                  ? HeroControllerScope.none(
                      key: const ValueKey('app-lock'),
                      child: Navigator(
                        onGenerateRoute: (_) => PageRouteBuilder<void>(
                          pageBuilder: (_, _, _) => const SessionLockScreen(),
                        ),
                      ),
                    )
                  : const SizedBox.shrink(key: ValueKey('app-unlocked')),
            ),
          ),
        ),
      ],
    );
  }
}
