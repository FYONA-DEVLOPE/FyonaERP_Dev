import '../../features/subscription/presentation/pages/desktop_plan_page.dart' show DeskHiringPage;
import 'package:fyona_flutter/core/desktop/desk_popups.dart';
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'desk_flags.dart';
import 'desk_keys.dart';
import '../../features/onboarding/fyona_tours.dart';
import '../../shared/widgets/fyona_dev_credit.dart';
import '../tour/fyona_tour.dart';
import 'desk_glass.dart' show FyonaLogoBadge;
import '../../shared/providers/current_user_provider.dart';
import '../../features/branches/data/branch_scope.dart';
import '../../features/dashboard/presentation/pages/widgets/business_services_grid.dart';
import '../../features/core_business/presentation/providers/business_sync_provider.dart';
import '../../features/employees/presentation/providers/employee_providers.dart';
import '../../features/workspace/presentation/workspace_providers.dart';
import '../../shared/widgets/app_drawer.dart';
import '../../shared/widgets/maintenance_motion.dart';
import '../localization/app_localizations.dart';
import '../router/route_names.dart';
import 'desktop_sessions.dart';
import 'desktop_shortcuts.dart';

/// The computer frame (owner 11-12): a dark-red glass side menu (right in
/// Arabic, left in English) holding every Business button, the invoice
/// sessions bar on top, and the working area in front of the merchant.
/// The buttons, screens, texts and sounds are the phone's own.
class DesktopFrame extends ConsumerStatefulWidget {
  const DesktopFrame({
    super.key,
    required this.location,
    required this.header,
    required this.content,
  });

  /// The route on screen (matched location).
  final String location;

  /// The app's own top bar (branch, notifications, profile).
  final Widget header;
  final Widget content;

  @override
  ConsumerState<DesktopFrame> createState() => _DesktopFrameState();
}

/// Side menu width, saved on this computer. Dragging its edge resizes it.
class DesktopMenuWidth extends StateNotifier<double> {
  DesktopMenuWidth() : super(kDefault) {
    _load();
  }

  static const kMin = 78.0;
  static const kMax = 330.0;
  static const kDefault = 248.0;
  static const kCompact = 150.0; // below this only the icons show
  static const _pref = 'desktop_menu_width_v1';
  double _beforeCollapse = kDefault;

  Future<void> _load() async {
    try {
      final v = (await SharedPreferences.getInstance()).getDouble(_pref);
      if (v != null && mounted) state = v.clamp(kMin, kMax);
    } catch (_) {}
  }

  void drag(double delta) => state = (state + delta).clamp(kMin, kMax);

  Future<void> save() async {
    try {
      await (await SharedPreferences.getInstance()).setDouble(_pref, state);
    } catch (_) {}
  }

  void toggle() {
    if (state > kCompact) {
      _beforeCollapse = state;
      state = kMin;
    } else {
      state = _beforeCollapse < kCompact ? kDefault : _beforeCollapse;
    }
    save();
  }
}

final desktopMenuWidthProvider =
    StateNotifierProvider<DesktopMenuWidth, double>(
      (ref) => DesktopMenuWidth(),
    );

/// The palette of the computer frame: deep blood-red / liver tones.
abstract final class DeskColors {
  static const blood = Color(0xFF6E0B1C);
  static const liver = Color(0xFF4A0912);
  static const garnet = Color(0xFF8E1530);
  static const ink = Color(0xFF2B050B);
  static const champagne = Color(0xFFF2D7A6);
}

class _DesktopFrameState extends ConsumerState<DesktopFrame> {
  String? _reported;
  GoRouterDelegate? _delegate;

  // The keyboard's three areas (F6 walks them): Tab and the arrows stay
  // inside the one in use, so a cashier tabbing through an invoice never
  // lands in the side menu.
  final _menuArea = FocusScopeNode(debugLabel: 'desk-menu');
  final _barArea = FocusScopeNode(debugLabel: 'desk-sessions');
  final _pageArea = FocusScopeNode(debugLabel: 'desk-page');

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Pages opened with push (the profile from the top bar) leave the shell
    // location unchanged: the side menu follows the router's real location.
    final delegate = GoRouter.maybeOf(context)?.routerDelegate;
    if (delegate != _delegate) {
      _delegate?.removeListener(_onRoute);
      _delegate = delegate?..addListener(_onRoute);
    }
  }

  void _onRoute() {
    if (mounted) setState(() {});
  }

  /// The screen really on top (including pushed pages).
  String _liveLocation() {
    try {
      // `state` is the top-most page (a pushed one included); the
      // configuration's uri stays on the base location.
      final path = _delegate?.state.uri.path;
      if (path != null && path.isNotEmpty) return path;
    } catch (_) {}
    return widget.location;
  }

  @override
  void dispose() {
    _delegate?.removeListener(_onRoute);
    HardwareKeyboard.instance.removeHandler(_onKey);
    _menuArea.dispose();
    _barArea.dispose();
    _pageArea.dispose();
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (!mounted) return false;
    // A dialog / sheet on top keeps the keyboard to itself.
    if (ModalRoute.of(context)?.isCurrent == false) return false;
    if (event is KeyDownEvent || event is KeyRepeatEvent) _arrowAcross(event);
    if (event is KeyDownEvent) {
      final hw = HardwareKeyboard.instance;
      // Alt + 1…9: that session of the top bar, directly.
      if (hw.isAltPressed && !hw.isControlPressed && !hw.isShiftPressed) {
        final n = _digits.indexOf(event.logicalKey) % 9;
        if (n >= 0 && _digits.contains(event.logicalKey)) {
          if (_topIsPage()) {
            final to = ref.read(desktopSessionsProvider.notifier).at(n + 1);
            if (to != null) _goSession(to);
          }
          return true;
        }
      }
      // Esc: back from a page opened over the workspace (dialogs, menus
      // and sheets close themselves on Esc).
      if (event.logicalKey == LogicalKeyboardKey.escape &&
          !hw.isAltPressed &&
          !hw.isControlPressed) {
        if (_topIsPage() && GoRouter.of(context).canPop()) {
          GoRouter.of(context).pop();
          return true;
        }
        return false;
      }
    }
    final action = ref.read(desktopShortcutsProvider).actionFor(event);
    if (action != null && !_topIsPage()) return false;
    if (action == null) return false;
    unawaited(_perform(action));
    return true;
  }

  static final _digits = [
    LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3, LogicalKeyboardKey.digit4,
    LogicalKeyboardKey.digit5, LogicalKeyboardKey.digit6,
    LogicalKeyboardKey.digit7, LogicalKeyboardKey.digit8,
    LogicalKeyboardKey.digit9,
    LogicalKeyboardKey.numpad1, LogicalKeyboardKey.numpad2,
    LogicalKeyboardKey.numpad3, LogicalKeyboardKey.numpad4,
    LogicalKeyboardKey.numpad5, LogicalKeyboardKey.numpad6,
    LogicalKeyboardKey.numpad7, LogicalKeyboardKey.numpad8,
    LogicalKeyboardKey.numpad9,
  ];

  /// No dialog, menu or sheet is open over the app (those keep the
  /// keyboard to themselves).
  bool _topIsPage() {
    Route<dynamic>? top;
    Navigator.of(context, rootNavigator: true).popUntil((route) {
      top = route;
      return true;
    });
    return top is! PopupRoute;
  }

  /// The session drawn to the left / right of the one on screen (the bar
  /// runs right-to-left in Arabic).
  void _stepSession({required bool left}) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final to = ref
        .read(desktopSessionsProvider.notifier)
        .step(left == rtl ? 1 : -1);
    if (to != null) _goSession(to);
  }

  static final _arrows = {
    LogicalKeyboardKey.arrowLeft: TraversalDirection.left,
    LogicalKeyboardKey.arrowRight: TraversalDirection.right,
    LogicalKeyboardKey.arrowUp: TraversalDirection.up,
    LogicalKeyboardKey.arrowDown: TraversalDirection.down,
  };

  /// The arrows walk the whole window (owner 14-12: «the arrows would not
  /// go to the side menu»). Inside one area Flutter moves the focus itself;
  /// when an arrow finds nothing further in its direction, it crosses to
  /// the neighbouring area: the side menu beside the page, the sessions bar
  /// above it. Typing in a field keeps its arrows for the text.
  void _arrowAcross(KeyEvent event) {
    final direction = _arrows[event.logicalKey];
    if (direction == null) return;
    final hw = HardwareKeyboard.instance;
    if (hw.isAltPressed || hw.isControlPressed || hw.isMetaPressed) return;
    if (!_topIsPage()) return;
    final before = FocusManager.instance.primaryFocus;
    final at = before?.context;
    if (at != null &&
        (at.widget is EditableText ||
            at.findAncestorWidgetOfExactType<EditableText>() != null)) {
      return;
    }
    // Judged after the key did its own work inside the area.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!identical(FocusManager.instance.primaryFocus, before)) return;
      final rtl = Directionality.of(context) == TextDirection.rtl;
      final toMenu = rtl ? TraversalDirection.right : TraversalDirection.left;
      final fromMenu = rtl ? TraversalDirection.left : TraversalDirection.right;
      FocusScopeNode? next;
      if (_menuArea.hasFocus) {
        if (direction == fromMenu) next = _pageArea;
      } else if (_barArea.hasFocus) {
        if (direction == TraversalDirection.down) next = _pageArea;
        if (direction == toMenu) next = _menuArea;
      } else {
        // The page (or nothing yet).
        if (direction == toMenu) next = _menuArea;
        if (direction == TraversalDirection.up) next = _barArea;
      }
      if (next == null) return;
      final area = next;
      area.requestFocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && area.hasFocus && area.focusedChild == null) {
          area.nextFocus();
        }
      });
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  /// F6: the page → the side menu → the sessions bar → the page.
  void _focusNextArea() {
    final areas = [_pageArea, _menuArea, _barArea];
    final at = areas.indexWhere((a) => a.hasFocus);
    final next = areas[(at + 1) % areas.length];
    next.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && next.focusedChild == null) next.nextFocus();
    });
  }

  void _pushOnce(String route) {
    if (_liveLocation() == route) return;
    context.push(route);
  }

  Future<void> _perform(DesktopAction action) async {
    final sessions = ref.read(desktopSessionsProvider.notifier);
    switch (action) {
      case DesktopAction.newSale:
        _openSession(DesktopSessionKind.sale);
      case DesktopAction.newPurchase:
        _openSession(DesktopSessionKind.purchase);
      case DesktopAction.newSaleReturn:
        _openSession(DesktopSessionKind.saleReturn);
      case DesktopAction.newPurchaseReturn:
        _openSession(DesktopSessionKind.purchaseReturn);
      case DesktopAction.closeSession:
        await _closeSession(ref.read(desktopSessionsProvider).activeId);
      case DesktopAction.nextSession:
        final to = sessions.cycle(
          back: HardwareKeyboard.instance.isShiftPressed,
        );
        if (to != null && mounted) context.go(to);
      case DesktopAction.sessionLeft:
        _stepSession(left: true);
      case DesktopAction.sessionRight:
        _stepSession(left: false);
      case DesktopAction.profile:
        _pushOnce(RouteNames.businessProfile);
      case DesktopAction.notifications:
        _pushOnce(RouteNames.notifications);
      case DesktopAction.switchBranch:
        AppDrawer.openDeskBranchMenu?.call();
      case DesktopAction.sara:
        await _service('bizSara');
      case DesktopAction.focusArea:
        _focusNextArea();
      case DesktopAction.home:
        _workspace(RouteNames.dashboard);
      case DesktopAction.invoices:
        await _service('bizInvoices');
      case DesktopAction.customers:
        await _service('bizCustomers');
      case DesktopAction.suppliers:
        await _service('bizSuppliers');
      case DesktopAction.inventory:
        await _service('bizWarehouse');
      case DesktopAction.employees:
        await _service('bizEmployees');
      case DesktopAction.banks:
        _workspace('/banks');
      case DesktopAction.debts:
        _workspace(RouteNames.debts);
      case DesktopAction.reports:
        _workspace(RouteNames.reports);
      case DesktopAction.toggleMenu:
        ref.read(desktopMenuWidthProvider.notifier).toggle();
      case DesktopAction.shortcuts:
        _workspace(RouteNames.desktopShortcuts);
    }
  }

  bool _readOnlyInvoice() => BranchScope.readOnly;

  /// Shows a session's screen. The router may refuse it (a gate sends the
  /// app elsewhere, e.g. while a new store's ledger is still preparing):
  /// the location then never changes, so check where it really landed and
  /// end the session instead of leaving a tab over another screen.
  void _goSession(String to) {
    context.go(to);
    // The router settles a few frames later (its redirects are awaited).
    // Judging on the very next frame took the screen being left for a
    // refusal and closed the session just opened — the invoices that
    // «vanished» when moving between sessions (owner 13-12).
    final goal = Uri.parse(to).path;
    final asked = ++_goSeq;
    var frames = 0;
    void check(_) {
      if (!mounted || asked != _goSeq) return;
      final now = GoRouter.of(
        context,
      ).routerDelegate.currentConfiguration.uri.toString();
      if (Uri.parse(now).path == goal) return;
      if (++frames < 45) {
        WidgetsBinding.instance.addPostFrameCallback(check);
        WidgetsBinding.instance.scheduleFrame();
        return;
      }
      ref.read(desktopSessionsProvider.notifier).routeChanged(now);
    }

    WidgetsBinding.instance.addPostFrameCallback(check);
  }

  int _goSeq = 0;

  static bool _mayReturn(WidgetRef ref, DesktopSessionKind kind) => ref.read(
    employeeCanProvider(
      kind == DesktopSessionKind.saleReturn
          ? 'sales.returns'
          : 'purchases.returns',
    ),
  );

  void _openSession(DesktopSessionKind kind) {
    if (_readOnlyInvoice()) {
      unawaited(showBusinessReadOnlyDialog(context));
      return;
    }
    final allowed = BusinessServicesGrid.allowedKeys(ref);
    final key = switch (kind) {
      DesktopSessionKind.sale => 'bizSaleInvoice',
      DesktopSessionKind.purchase => 'bizPurchaseInvoice',
      _ => 'bizReturns',
    };
    if (!allowed.contains(key)) return;
    if (kind.isReturn && !_mayReturn(ref, kind)) return;
    final to = ref.read(desktopSessionsProvider.notifier).open(kind);
    if (to == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context).translate('deskSessionsFull'),
            style: const TextStyle(fontFamily: 'Cairo'),
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    HapticFeedback.selectionClick();
    _goSession(to);
  }

  Future<void> _closeSession(String id) async {
    final sessions = ref.read(desktopSessionsProvider.notifier);
    if (id == 'workspace') return;
    if (sessions.hasData(id)) {
      final ok = await showFyDialog<bool>(
        context: context,
        builder: (ctx) => _CloseSessionDialog(),
      );
      if (ok != true || !mounted) return;
    }
    final to = sessions.close(id);
    if (mounted) context.go(to);
  }

  void _workspace(String route) {
    ref.read(desktopSessionsProvider.notifier).showWorkspace(route);
    context.go(route);
  }

  Future<void> _service(String key) async {
    if (!BusinessServicesGrid.allowedKeys(ref).contains(key)) return;
    final sessions = ref.read(desktopSessionsProvider.notifier);
    final active = ref.read(desktopSessionsProvider).active;
    if (active.isInvoice) {
      final at = sessions.activate('workspace');
      if (at != null) context.go(at);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }
    await BusinessServicesGrid.open(
      context,
      key,
      replace: true,
      onInvoice: (k) async => _openOrFocus(
        k == 'bizSaleInvoice'
            ? DesktopSessionKind.sale
            : DesktopSessionKind.purchase,
      ),
    );
  }

  Future<void> _openOrFocus(DesktopSessionKind kind) async {
    if (_readOnlyInvoice()) {
      await showBusinessReadOnlyDialog(context);
      return;
    }
    final to = ref.read(desktopSessionsProvider.notifier).openOrFocus(kind);
    if (to != null && mounted) _goSession(to);
  }

  Future<void> _tab(
    String route,
    String maintenanceKey,
    String labelKey,
  ) async {
    if (await blockIfMaintenance(
      context,
      maintenanceKey,
      label: AppLocalizations.of(context).translate(labelKey),
    )) {
      return;
    }
    if (mounted) _workspace(route);
  }

  @override
  Widget build(BuildContext context) {
    final location = widget.location;
    if (_reported != location) {
      _reported = location;
      // After this frame: the session bar is a listener of the same state.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted)
          ref.read(desktopSessionsProvider.notifier).routeChanged(location);
      });
    }
    // Another branch: its own sessions are in the bar now; an invoice of
    // the branch left behind must not stay on screen.
    ref.listen(desktopSessionsProvider.select((s) => s.branch), (_, _) {
      final at = _liveLocation();
      if (at.startsWith(RouteNames.salesAdd) ||
          at.startsWith(RouteNames.purchasesAdd) ||
          at.startsWith(RouteNames.returnsAdd) ||
          at.startsWith(RouteNames.returnsPickInvoice)) {
        context.go(RouteNames.dashboard);
      }
    });
    // Another account on this computer starts with no sessions at all.
    ref.listen(currentUserProvider.select((u) => u?.id), (before, now) {
      if (before != null && before != now) {
        ref.read(desktopSessionsProvider.notifier).forgetAll();
      }
    });
    final sessions = ref.watch(desktopSessionsProvider);
    // A narrow window keeps the page wide: the menu folds to its icons.
    final saved = ref.watch(desktopMenuWidthProvider);
    final width = MediaQuery.sizeOf(context).width < 1120
        ? DesktopMenuWidth.kMin
        : saved;
    return Row(
      children: [
        FocusScope(
          node: _menuArea,
          child: _SideMenu(
          width: width,
          location: _liveLocation(),
          activeSession: sessions.active,
          onHome: () => _workspace(RouteNames.dashboard),
          onPush: (route) => context.push(route),
          onService: _service,
          onTab: _tab,
          onShortcuts: () => _workspace(RouteNames.desktopShortcuts),
        )),
        Expanded(
          child: Column(
            children: [
              FocusScope(
                node: _barArea,
                child: _SessionBar(
                state: sessions,
                onSelect: (id) {
                  final to = ref
                      .read(desktopSessionsProvider.notifier)
                      .activate(id);
                  if (to != null) _goSession(to);
                },
                onClose: _closeSession,
                onNew: _openSession,
              )),
              Expanded(
                child: FocusScope(
                  node: _pageArea,
                  child: Column(
                    children: [
                      widget.header,
                      if (ref.watch(businessSyncWaitingCopyProvider))
                        const _WaitingCopyNotice(),
                      Expanded(
                        child: KeyedSubtree(
                          // Each session is its own page (a fresh invoice form).
                          key: ValueKey('desk-session-${sessions.activeId}'),
                          child: DeskContentFrame(
                            fullWidth:
                                _liveLocation() == RouteNames.banks ||
                                _liveLocation() == RouteNames.dashboard,
                            child: widget.content,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Computer pages (owner 11-12: «buttons as wide as the screen»): the phone
/// pages keep every feature, but on the computer their buttons are sized to
/// their content (the phone theme stretches them to the full width) and the
/// page keeps a readable width in the middle of large screens.
class DeskContentFrame extends StatelessWidget {
  const DeskContentFrame({
    super.key,
    required this.child,
    this.fullWidth = false,
  });

  final Widget child;

  /// Pages that lay themselves out across the width (Banks: the cards).
  final bool fullWidth;

  static const double maxWidth = 1180;

  static ButtonStyle _size(ButtonStyle? s) =>
      (s ?? const ButtonStyle()).copyWith(
        minimumSize: const WidgetStatePropertyAll(Size(64, 44)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        ),
        textStyle: WidgetStatePropertyAll(
          (s?.textStyle?.resolve(const {}) ??
                  const TextStyle(fontFamily: 'Cairo'))
              .copyWith(fontSize: 14.5, fontFamilyFallback: _flags),
        ),
      );

  /// Owner 13-12 («الدول تظهر حروفاً»): Windows draws a flag as its two
  /// letters. The flags font is the fallback of the app's text, but buttons,
  /// dialogs, chips, tabs and menus put their own style in place of it — so
  /// they are given the same fallback here (computer only).
  static const _flags = [kDeskFlagsFont];
  static TextStyle? _f(TextStyle? s) => s?.copyWith(fontFamilyFallback: _flags);
  static ButtonStyle? _fb(ButtonStyle? s) => s?.copyWith(
    textStyle: WidgetStatePropertyAll(
      (s.textStyle?.resolve(const {}) ?? const TextStyle(fontFamily: 'Cairo'))
          .copyWith(fontFamilyFallback: _flags),
    ),
  );

  static ThemeData theme(ThemeData t) => t.copyWith(
    // A page opens with a short fade of the new page only. The framework's
    // own computer transition redraws two whole windows, scaled and faded,
    // for 300 ms — slow to open every page on a weak PC (owner 19-12).
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.windows: DeskPageTransitionsBuilder(),
        TargetPlatform.linux: DeskPageTransitionsBuilder(),
        TargetPlatform.macOS: DeskPageTransitionsBuilder(),
      },
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: _size(t.elevatedButtonTheme.style),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: _size(t.filledButtonTheme.style),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: _size(t.outlinedButtonTheme.style),
    ),
    textButtonTheme: TextButtonThemeData(style: _fb(t.textButtonTheme.style)),
    appBarTheme: t.appBarTheme.copyWith(
      titleTextStyle: _f(t.appBarTheme.titleTextStyle),
    ),
    dialogTheme: t.dialogTheme.copyWith(
      titleTextStyle: _f(t.dialogTheme.titleTextStyle),
      contentTextStyle: _f(t.dialogTheme.contentTextStyle),
    ),
    snackBarTheme: t.snackBarTheme.copyWith(
      contentTextStyle: _f(t.snackBarTheme.contentTextStyle),
    ),
    chipTheme: t.chipTheme.copyWith(labelStyle: _f(t.chipTheme.labelStyle)),
    tabBarTheme: t.tabBarTheme.copyWith(
      labelStyle: _f(t.tabBarTheme.labelStyle),
      unselectedLabelStyle: _f(t.tabBarTheme.unselectedLabelStyle),
    ),
    tooltipTheme: t.tooltipTheme.copyWith(textStyle: _f(t.tooltipTheme.textStyle)),
    popupMenuTheme: t.popupMenuTheme.copyWith(
      textStyle: _f(t.popupMenuTheme.textStyle),
    ),
    inputDecorationTheme: t.inputDecorationTheme.copyWith(
      labelStyle: _f(t.inputDecorationTheme.labelStyle),
      hintStyle: _f(t.inputDecorationTheme.hintStyle),
    ),
    // Sheets keep a panel's width on a wide screen.
    bottomSheetTheme: t.bottomSheetTheme.copyWith(
      constraints: const BoxConstraints(maxWidth: 600),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final themed = Theme(data: theme(Theme.of(context)), child: child);
    if (fullWidth) return themed;
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth <= maxWidth + 40) return themed;
        return ColoredBox(
          color: Theme.of(context).scaffoldBackgroundColor,
          child: Center(
            child: SizedBox(width: maxWidth, child: themed),
          ),
        );
      },
    );
  }
}

/// Owner 13-12: a new computer showed only what was done on it. The store's
/// data lives on the merchant's devices; until one of them hands the full
/// copy over, the screen says so instead of looking like an empty store.
class _WaitingCopyNotice extends StatelessWidget {
  const _WaitingCopyNotice();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Container(
      key: const ValueKey('desk-waiting-copy'),
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(14, 2, 14, 6),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF4E0),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2B45C)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(Icons.sync_problem_rounded, size: 19, color: Color(0xFF8A5A00)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.translate('deskSyncWaitingTitle'),
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF5C3B00),
                  ),
                ),
                Text(
                  l10n.translate('deskSyncWaitingBody'),
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 11.5,
                    height: 1.5,
                    color: Color(0xFF6B4A12),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────── Side menu ───────────────────────────

class _MenuEntry {
  const _MenuEntry(this.key, this.route, {this.icon});
  final String key;
  final String? route;
  final IconData? icon;
}

class _SideMenu extends ConsumerWidget {
  const _SideMenu({
    required this.width,
    required this.location,
    required this.activeSession,
    required this.onHome,
    required this.onPush,
    required this.onService,
    required this.onTab,
    required this.onShortcuts,
  });

  final double width;
  final String location;
  final DesktopSession activeSession;
  final VoidCallback onHome;

  /// Pages of the account itself, opened over the workspace (branches, the
  /// subscription).
  final void Function(String route) onPush;
  final Future<void> Function(String key) onService;
  final Future<void> Function(
    String route,
    String maintenanceKey,
    String labelKey,
  )
  onTab;
  final VoidCallback onShortcuts;

  static const _routes = {
    'bizSaleInvoice': RouteNames.salesAdd,
    'bizPurchaseInvoice': RouteNames.purchasesAdd,
    'bizReturns': RouteNames.returns,
    'bizCustomers': RouteNames.customers,
    'bizSuppliers': RouteNames.suppliers,
    'bizWarehouse': RouteNames.inventory,
    'bizExpenses': RouteNames.businessIncomeExpense,
    'bizReconcile': RouteNames.reconciliation,
    'bizInvoices': RouteNames.invoices,
    'bizTransactions': RouteNames.businessTransactions,
    'bizEmployees': '/employees',
    'bizSara': RouteNames.ai,
  };

  bool _isActive(String key) {
    if (key == 'bizSaleInvoice')
      return activeSession.kind == DesktopSessionKind.sale;
    if (key == 'bizPurchaseInvoice')
      return activeSession.kind == DesktopSessionKind.purchase;
    if (key == 'bizReturns' && activeSession.kind.isReturn) return true;
    if (activeSession.isInvoice) return false;
    final r = _routes[key];
    return r != null && location.startsWith(r);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final compact = width < DesktopMenuWidth.kCompact;
    final services = BusinessServicesGrid.allowedKeys(ref);
    final tabs = <(_MenuEntry, bool)>[
      (
        const _MenuEntry(
          'bizBanks',
          '/banks',
          icon: Icons.account_balance_outlined,
        ),
        ref.watch(employeeCanProvider('banks')),
      ),
      (
        const _MenuEntry(
          'bizDebts',
          RouteNames.debts,
          icon: Icons.monetization_on_outlined,
        ),
        ref.watch(businessVisibleProvider('debts')),
      ),
      (
        const _MenuEntry(
          'bizReports',
          RouteNames.reports,
          icon: Icons.assessment_outlined,
        ),
        ref.watch(employeeAnyReportProvider),
      ),
    ];
    final user = ref.watch(currentUserProvider);
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    // The drawer's own rule for «إدارة الفروع»: the owner, in their own store.
    final ownerHere =
        ((user?.role ?? '').toLowerCase() == 'owner' ||
            (user?.isPlatformAdmin ?? false)) &&
        ref.watch(employeeWorkspaceCompanyProvider) == null;

    final jobRequests =
        ref.watch(deskPendingJobRequestsProvider).valueOrNull ?? 0;
    void openHiring() => Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(builder: (_) => const DeskHiringPage()),
    );
    // A new request while the app is open: a notice that opens it directly.
    ref.listen(deskPendingJobRequestsProvider, (before, now) {
      if ((now.valueOrNull ?? 0) <= (before?.valueOrNull ?? 0)) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      if (messenger == null) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 12),
            behavior: SnackBarBehavior.floating,
            content: Text(
              l10n.translate('deskJobRequestNotice'),
              style: const TextStyle(fontFamily: 'Cairo'),
            ),
            action: SnackBarAction(
              label: l10n.translate('deskJobRequestOpen'),
              onPressed: openHiring,
            ),
          ),
        );
    });

    Widget item({
      required String label,
      required Widget icon,
      required bool active,
      required VoidCallback onTap,
      String? hint,
    }) => _GlassMenuButton(
      label: label,
      icon: icon,
      active: active,
      compact: compact,
      tooltip: hint,
      onTap: onTap,
    );

    final menu = Container(
      width: width,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            DeskColors.garnet,
            DeskColors.blood,
            DeskColors.liver,
            DeskColors.ink,
          ],
          stops: [0, 0.35, 0.75, 1],
        ),
      ),
      child: Stack(
        children: [
          // Soft light blooms under the glass (what the blur bends).
          const Positioned(
            top: -60,
            left: -40,
            child: _Bloom(size: 220, alpha: 70),
          ),
          const Positioned(
            bottom: 120,
            right: -70,
            child: _Bloom(size: 240, alpha: 46),
          ),
          Column(
            children: [
              _MenuBrand(
                compact: compact,
                name: user?.fullName,
                // Owner 13-12: the branch in use, in front of the app's name;
                // a tap switches (the phone drawer's own circle and list).
                branch: AppDrawer.deskBranchCircle(
                  user: user,
                  currentRoute: location,
                  deskCompact: compact,
                ),
              ),
              Expanded(
                child: _SaraTourWatch(
                  child: ScrollConfiguration(
                  behavior: const _NoGlow(),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
                    children: [
                      // Owner 13-12: the Home button is back — bank cards,
                      // the notice spaces and the latest operations.
                      item(
                        label: l10n.translate('bizHome'),
                        icon: const Icon(
                          Icons.home_outlined,
                          size: 21,
                          color: Colors.white,
                        ),
                        active:
                            !activeSession.isInvoice &&
                            location == RouteNames.dashboard,
                        onTap: onHome,
                      ),
                      _MenuSection(
                        label: l10n.translate('deskMenuWork'),
                        compact: compact,
                      ),
                      for (final key in services)
                        if (key == 'bizSara')
                          // The first-time explainer points at this button.
                          TourAnchor(
                            id: 'desk.sara',
                            child: item(
                              label: l10n.translate(key),
                              icon: BusinessServicesGrid.glyph(
                                context,
                                key,
                                size: 21,
                                color: Colors.white,
                              ),
                              active: _isActive(key),
                              onTap: () => onService(key),
                            ),
                          )
                        else
                        item(
                          label: l10n.translate(key),
                          icon: BusinessServicesGrid.glyph(
                            context,
                            key,
                            size: 21,
                            color: Colors.white,
                          ),
                          active: _isActive(key),
                          onTap: () => onService(key),
                        ),
                      _MenuSection(
                        label: l10n.translate('deskMenuMoney'),
                        compact: compact,
                      ),
                      for (final (entry, visible) in tabs)
                        if (visible)
                          item(
                            label: l10n.translate(entry.key),
                            icon: Icon(
                              entry.icon,
                              size: 21,
                              color: Colors.white,
                            ),
                            active:
                                !activeSession.isInvoice &&
                                location.startsWith(entry.route!),
                            onTap: () => onTab(
                              entry.route!,
                              'business/${entry.route!.replaceFirst('/', '')}',
                              entry.key,
                            ),
                          ),
                      // Owner 13-12: the account's own pages, in the menu.
                      _MenuSection(
                        label: l10n.translate('deskMenuAccount'),
                        compact: compact,
                      ),
                      if (ownerHere && ref.watch(workspaceAllowsProvider('branches')))
                        item(
                          label: l10n.translate('branchManagement'),
                          icon: const Icon(
                            Icons.store_mall_directory_outlined,
                            size: 21,
                            color: Colors.white,
                          ),
                          active: location.startsWith('/branches'),
                          onTap: () => onPush('/branches'),
                        ),
                      item(
                        label: l10n.translate('activateSubscription'),
                        icon: const Icon(
                          Icons.workspace_premium_outlined,
                          size: 21,
                          color: Colors.white,
                        ),
                        active: location.startsWith(RouteNames.subscription),
                        onTap: () => onPush(RouteNames.subscription),
                      ),
                      // Owner 14-12: inside the workspace «التوظيف» shows
                      // only while a merchant's job request is waiting.
                      if (jobRequests > 0)
                        item(
                          label:
                              '${l10n.translate('deskEmploymentTitle')} ($jobRequests)',
                          icon: const Icon(
                            Icons.badge_outlined,
                            size: 21,
                            color: Colors.white,
                          ),
                          active: false,
                          onTap: openHiring,
                        ),
                    ],
                  ),
                )),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
                child: item(
                  label: l10n.translate('deskShortcutsTitle'),
                  icon: const Icon(
                    Icons.keyboard_alt_outlined,
                    size: 21,
                    color: Colors.white,
                  ),
                  active: location == RouteNames.desktopShortcuts,
                  onTap: onShortcuts,
                ),
              ),
              // The company that built the system (owner 13-12): the same
              // mark, light pass and link as in the phone's side menu, on
              // the menu's dark glass.
              if (!compact)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Theme(
                    data: ThemeData(brightness: Brightness.dark),
                    child: const FyonaDevCredit(height: 19),
                  ),
                )
              else
                const SizedBox(height: 6),
            ],
          ),
        ],
      ),
    );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        menu,
        // The edge facing the work area: drag to resize.
        PositionedDirectional(
          top: 0,
          bottom: 0,
          end: -4,
          child: _ResizeHandle(isRtl: isRtl),
        ),
      ],
    );
  }
}

/// Starts Sara's first-time explainer the moment her button is wholly in
/// view inside the side menu — at once on a tall window, or when the
/// merchant scrolls the menu down to it (owner 13-12).
class _SaraTourWatch extends StatefulWidget {
  const _SaraTourWatch({required this.child});
  final Widget child;

  @override
  State<_SaraTourWatch> createState() => _SaraTourWatchState();
}

class _SaraTourWatchState extends State<_SaraTourWatch> {
  bool _done = false;
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    if (!FyonaTour.enabled) {
      _done = true;
      return;
    }
    unawaited(() async {
      _done = await FyonaTour.isDone('desk_sara_v1');
      _look();
    }());
  }

  void _look() {
    if (_done || _asking || !mounted) return;
    final button = TourAnchor.rectOf('desk.sara');
    final box = context.findRenderObject();
    if (button == null || box is! RenderBox || !box.hasSize) return;
    final view = box.localToGlobal(Offset.zero) & box.size;
    // Wholly inside the menu's list (not half under its edge).
    if (button.top < view.top || button.bottom > view.bottom) return;
    _asking = true;
    unawaited(() async {
      final played = await FyonaTours.deskSara(context);
      _asking = false;
      if (played) _done = true;
    }());
  }

  @override
  Widget build(BuildContext context) {
    if (!_done) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _look());
    }
    return NotificationListener<ScrollEndNotification>(
      onNotification: (_) {
        _look();
        return false;
      },
      child: widget.child,
    );
  }
}

class _ResizeHandle extends ConsumerStatefulWidget {
  const _ResizeHandle({required this.isRtl});
  final bool isRtl;

  @override
  ConsumerState<_ResizeHandle> createState() => _ResizeHandleState();
}

class _ResizeHandleState extends ConsumerState<_ResizeHandle> {
  bool _hover = false;
  bool _drag = false;

  @override
  Widget build(BuildContext context) {
    final on = _hover || _drag;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: (_) => setState(() => _drag = true),
        onHorizontalDragUpdate: (d) => ref
            .read(desktopMenuWidthProvider.notifier)
            // Arabic: the menu is on the right — dragging left widens it.
            .drag(widget.isRtl ? -d.delta.dx : d.delta.dx),
        onHorizontalDragEnd: (_) {
          setState(() => _drag = false);
          ref.read(desktopMenuWidthProvider.notifier).save();
        },
        onDoubleTap: () => ref.read(desktopMenuWidthProvider.notifier).toggle(),
        child: SizedBox(
          width: 8,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: on ? 3 : 0,
              height: on ? 64 : 0,
              decoration: BoxDecoration(
                color: DeskColors.champagne.withAlpha(220),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuBrand extends StatelessWidget {
  const _MenuBrand({required this.compact, this.name, this.branch});
  final bool compact;
  final String? name;
  final Widget? branch;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    const logo = FyonaLogoBadge(size: 42);
    return Padding(
      padding: EdgeInsets.fromLTRB(compact ? 0 : 16, 18, compact ? 0 : 16, 10),
      child: compact
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                logo,
                if (branch != null) ...[const SizedBox(height: 8), branch!],
              ],
            )
          : Row(
              children: [
                logo,
                const SizedBox(width: 10),
                // One line, level with the middle of the logo (owner 14-12:
                // «FYONA ERP» only, no «نسخة الكمبيوتر» under it).
                const Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      'FYONA ERP',
                      maxLines: 1,
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.w900,
                        fontSize: 17,
                        letterSpacing: 2,
                        color: Colors.white,
                        height: 1.1,
                      ),
                    ),
                  ),
                ),
                if (branch != null) ...[const SizedBox(width: 6), branch!],
              ],
            ),
    );
  }
}

class _MenuSection extends StatelessWidget {
  const _MenuSection({required this.label, required this.compact});
  final String label;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (compact) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 14),
        child: Divider(height: 1, color: Colors.white.withAlpha(40)),
      );
    }
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 14, 12, 6),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
          color: Colors.white.withAlpha(150),
        ),
      ),
    );
  }
}

/// One glass button of the side menu: frosted, with a light rim; under the
/// mouse it lifts, glows and its icon leans forward.
class _GlassMenuButton extends StatefulWidget {
  const _GlassMenuButton({
    required this.label,
    required this.icon,
    required this.active,
    required this.compact,
    required this.onTap,
    this.tooltip,
  });

  final String label;
  final Widget icon;
  final bool active;
  final bool compact;
  final VoidCallback onTap;
  final String? tooltip;

  @override
  State<_GlassMenuButton> createState() => _GlassMenuButtonState();
}

class _GlassMenuButtonState extends State<_GlassMenuButton> {
  bool _mouse = false;
  bool _keys = false;
  bool _down = false;

  /// Lit by the mouse over it or by the keyboard standing on it.
  bool get _hover => _mouse || _keys;

  @override
  Widget build(BuildContext context) => DeskFocusable(
    onActivate: widget.onTap,
    builder: (context, focused) {
      _keys = focused;
      return _button(context);
    },
  );

  Widget _button(BuildContext context) {
    final active = widget.active;
    final lit = active || _hover;
    final body = AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      height: 44,
      padding: EdgeInsets.symmetric(horizontal: widget.compact ? 0 : 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: active
              ? [Colors.white.withAlpha(70), Colors.white.withAlpha(26)]
              : _hover
              ? [Colors.white.withAlpha(46), Colors.white.withAlpha(14)]
              : [Colors.white.withAlpha(14), Colors.white.withAlpha(4)],
        ),
        border: Border.all(
          color: _keys
              ? DeskColors.champagne
              : active
              ? DeskColors.champagne.withAlpha(170)
              : Colors.white.withAlpha(_hover ? 70 : 22),
          width: _keys ? 2 : (active ? 1.2 : 1),
        ),
        boxShadow: lit
            ? [
                BoxShadow(
                  color: (active ? DeskColors.champagne : Colors.black)
                      .withAlpha(active ? 40 : 60),
                  blurRadius: active ? 18 : 14,
                  offset: const Offset(0, 6),
                ),
              ]
            : const [],
      ),
      child: Row(
        mainAxisAlignment: widget.compact
            ? MainAxisAlignment.center
            : MainAxisAlignment.start,
        children: [
          AnimatedSlide(
            duration: const Duration(milliseconds: 180),
            offset: Offset(_hover && !widget.compact ? 0.08 : 0, 0),
            child: AnimatedScale(
              duration: const Duration(milliseconds: 180),
              scale: _hover ? 1.12 : 1,
              child: widget.icon,
            ),
          ),
          if (!widget.compact) ...[
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 13,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                  color: Colors.white.withAlpha(active || _hover ? 255 : 220),
                ),
              ),
            ),
            AnimatedOpacity(
              duration: const Duration(milliseconds: 180),
              opacity: active ? 1 : 0,
              child: Container(
                width: 6,
                height: 6,
                decoration: const BoxDecoration(
                  color: DeskColors.champagne,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ],
        ],
      ),
    );
    Widget button = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _mouse = true),
      onExit: (_) => setState(() {
        _mouse = false;
        _down = false;
      }),
      child: GestureDetector(
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          duration: const Duration(milliseconds: 120),
          scale: _down ? 0.97 : (_hover ? 1.02 : 1),
          // Owner 19-12: the computer edition was heavy on a weak PC. Every
          // button of the side menu blurred what is behind it on every
          // frame (some fifteen blurs always on screen) — over a smooth
          // gradient, where a blur changes nothing the eye can see.
          child: body,
        ),
      ),
    );
    if (widget.compact) {
      button = Tooltip(
        message: widget.label,
        waitDuration: const Duration(milliseconds: 300),
        child: button,
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: button,
    );
  }
}

class _Bloom extends StatelessWidget {
  const _Bloom({required this.size, required this.alpha});
  final double size;
  final int alpha;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [
            const Color(0xFFFF5A72).withAlpha(alpha),
            Colors.transparent,
          ],
        ),
      ),
    ),
  );
}

/// The computer's page change: the new page fades in quickly; the page under
/// it is not moved, scaled or faded.
class DeskPageTransitionsBuilder extends PageTransitionsBuilder {
  const DeskPageTransitionsBuilder();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 140);
  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 110);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => FadeTransition(
    opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
    child: child,
  );
}

/// Computer edition (owner 19-12): «أسحب بالماوس وأحدّث الصفحة». A mouse held
/// down drags a list like a finger does, so pulling a page down refreshes it
/// and lists move by dragging, in pages, dialogs and sheets alike.
class DeskScrollBehavior extends MaterialScrollBehavior {
  const DeskScrollBehavior();
  @override
  Set<ui.PointerDeviceKind> get dragDevices =>
      {...super.dragDevices, ui.PointerDeviceKind.mouse};
}

class _NoGlow extends ScrollBehavior {
  const _NoGlow();
  @override
  Set<ui.PointerDeviceKind> get dragDevices =>
      {...super.dragDevices, ui.PointerDeviceKind.mouse};
  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}

// ─────────────────────────── Sessions bar ───────────────────────────

class _SessionBar extends ConsumerWidget {
  const _SessionBar({
    required this.state,
    required this.onSelect,
    required this.onClose,
    required this.onNew,
  });

  final DesktopSessionsState state;
  final ValueChanged<String> onSelect;
  final Future<void> Function(String id) onClose;
  final ValueChanged<DesktopSessionKind> onNew;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final shortcuts = ref.watch(desktopShortcutsProvider);
    String hint(DesktopAction a) =>
        shortcuts.isOn(a) ? '  (${shortcuts.keys[a]!.label})' : '';
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF16171B) : const Color(0xFFF7F4F5),
        border: Border(
          bottom: BorderSide(
            color: dark ? Colors.white.withAlpha(18) : const Color(0xFFE6DDE0),
          ),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(vertical: 7),
              children: [
                for (final s in state.sessions)
                  _SessionTab(
                    session: s,
                    active: s.id == state.activeId,
                    hasData: ref
                        .read(desktopSessionsProvider.notifier)
                        .hasData(s.id),
                    label: switch (s.kind) {
                      DesktopSessionKind.workspace => l10n.translate(
                        'deskSessionWorkspace',
                      ),
                      DesktopSessionKind.sale => l10n.translate(
                        'deskSessionSale',
                        params: {'n': s.number},
                      ),
                      DesktopSessionKind.purchase => l10n.translate(
                        'deskSessionPurchase',
                        params: {'n': s.number},
                      ),
                      DesktopSessionKind.saleReturn => l10n.translate(
                        'deskSessionSaleReturn',
                        params: {'n': s.number},
                      ),
                      DesktopSessionKind.purchaseReturn => l10n.translate(
                        'deskSessionPurchaseReturn',
                        params: {'n': s.number},
                      ),
                    },
                    onTap: () => onSelect(s.id),
                    onClose: s.isInvoice ? () => onClose(s.id) : null,
                  ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          PopupMenuButton<DesktopSessionKind>(
            tooltip: l10n.translate('deskSessionNew'),
            position: PopupMenuPosition.under,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            onSelected: onNew,
            itemBuilder: (_) => [
              // Owner 15-12: what the employee may not do is not offered at
              // all (it used to be shown and answer «غير مصرح بالوصول»).
              if (ref.watch(businessVisibleProvider('sales.create')))
              PopupMenuItem(
                value: DesktopSessionKind.sale,
                child: _NewItem(
                  icon: BusinessServicesGrid.glyph(
                    context,
                    'bizSaleInvoice',
                    size: 20,
                  ),
                  label:
                      l10n.translate('deskNewSale') +
                      hint(DesktopAction.newSale),
                ),
              ),
              if (ref.watch(businessVisibleProvider('purchases.create')))
              PopupMenuItem(
                value: DesktopSessionKind.purchase,
                child: _NewItem(
                  icon: BusinessServicesGrid.glyph(
                    context,
                    'bizPurchaseInvoice',
                    size: 20,
                  ),
                  label:
                      l10n.translate('deskNewPurchase') +
                      hint(DesktopAction.newPurchase),
                ),
              ),
              if (BusinessServicesGrid.allowedKeys(ref).contains('bizReturns'))
                for (final kind in const [
                  DesktopSessionKind.saleReturn,
                  DesktopSessionKind.purchaseReturn,
                ])
                  if (_DesktopFrameState._mayReturn(ref, kind))
                    PopupMenuItem(
                      value: kind,
                      child: _NewItem(
                        icon: BusinessServicesGrid.glyph(
                          context,
                          'bizReturns',
                          size: 20,
                        ),
                        label: kind == DesktopSessionKind.saleReturn
                            ? l10n.translate('retCustomerReturn') +
                                  hint(DesktopAction.newSaleReturn)
                            : l10n.translate('retSupplierReturn') +
                                  hint(DesktopAction.newPurchaseReturn),
                      ),
                    ),
            ],
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [DeskColors.garnet, DeskColors.blood],
                ),
                borderRadius: BorderRadius.circular(11),
                boxShadow: [
                  BoxShadow(
                    color: DeskColors.blood.withAlpha(70),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: const Icon(
                Icons.add_rounded,
                color: Colors.white,
                size: 21,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NewItem extends StatelessWidget {
  const _NewItem({required this.icon, required this.label});
  final Widget icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      icon,
      const SizedBox(width: 10),
      Text(
        label,
        style: const TextStyle(
          fontFamily: 'Cairo',
          fontWeight: FontWeight.w600,
        ),
      ),
    ],
  );
}

class _SessionTab extends StatefulWidget {
  const _SessionTab({
    required this.session,
    required this.active,
    required this.hasData,
    required this.label,
    required this.onTap,
    this.onClose,
  });

  final DesktopSession session;
  final bool active;
  final bool hasData;
  final String label;
  final VoidCallback onTap;
  final VoidCallback? onClose;

  @override
  State<_SessionTab> createState() => _SessionTabState();
}

class _SessionTabState extends State<_SessionTab> {
  bool _mouse = false;
  bool _keys = false;
  bool get _hover => _mouse || _keys;

  @override
  Widget build(BuildContext context) => DeskFocusable(
    onActivate: widget.onTap,
    builder: (context, focused) {
      _keys = focused;
      return _tab(context);
    },
  );

  Widget _tab(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final active = widget.active;
    final fg = active
        ? Colors.white
        : (dark ? Colors.white70 : const Color(0xFF4A2B31));
    final icon = switch (widget.session.kind) {
      DesktopSessionKind.workspace => const Icon(
        Icons.dashboard_rounded,
        size: 16,
      ),
      DesktopSessionKind.sale => BusinessServicesGrid.glyph(
        context,
        'bizSaleInvoice',
        size: 16,
        color: fg,
      ),
      DesktopSessionKind.purchase => BusinessServicesGrid.glyph(
        context,
        'bizPurchaseInvoice',
        size: 16,
        color: fg,
      ),
      DesktopSessionKind.saleReturn ||
      DesktopSessionKind.purchaseReturn => BusinessServicesGrid.glyph(
        context,
        'bizReturns',
        size: 16,
        color: fg,
      ),
    };
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 6),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _mouse = true),
        onExit: (_) => setState(() => _mouse = false),
        child: GestureDetector(
          onTap: widget.onTap,
          onTertiaryTapUp: widget.onClose == null
              ? null
              : (_) => widget.onClose!(),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsetsDirectional.fromSTEB(12, 0, 6, 0),
            decoration: BoxDecoration(
              gradient: active
                  ? const LinearGradient(
                      colors: [DeskColors.garnet, DeskColors.blood],
                    )
                  : null,
              color: active
                  ? null
                  : (_hover
                        ? (dark
                              ? Colors.white.withAlpha(22)
                              : const Color(0xFFEDE3E6))
                        : (dark ? Colors.white.withAlpha(8) : Colors.white)),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                width: _keys ? 2 : 1,
                color: _keys
                    ? (active ? DeskColors.champagne : DeskColors.garnet)
                    : active
                    ? Colors.transparent
                    : (dark
                          ? Colors.white.withAlpha(20)
                          : const Color(0xFFE3D6DA)),
              ),
              boxShadow: active
                  ? [
                      BoxShadow(
                        color: DeskColors.blood.withAlpha(60),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : const [],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconTheme(
                  data: IconThemeData(color: fg),
                  child: icon,
                ),
                const SizedBox(width: 7),
                Text(
                  widget.label,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12.5,
                    fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                    color: fg,
                  ),
                ),
                if (widget.hasData) ...[
                  const SizedBox(width: 6),
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: active ? DeskColors.champagne : DeskColors.garnet,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
                if (widget.onClose != null) ...[
                  const SizedBox(width: 4),
                  InkResponse(
                    radius: 14,
                    onTap: widget.onClose,
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Icon(
                        Icons.close_rounded,
                        size: 14,
                        color: fg.withAlpha(200),
                      ),
                    ),
                  ),
                ] else
                  const SizedBox(width: 6),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CloseSessionDialog extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        l10n.translate('deskCloseSessionTitle'),
        style: const TextStyle(
          fontFamily: 'Cairo',
          fontWeight: FontWeight.w800,
        ),
      ),
      content: Text(
        l10n.translate('deskCloseSessionBody'),
        style: const TextStyle(fontFamily: 'Cairo'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(
            l10n.translate('cancel'),
            style: const TextStyle(fontFamily: 'Cairo'),
          ),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size(
              0,
              44,
            ), // the app theme makes buttons full-width
            backgroundColor: DeskColors.blood,
          ),
          onPressed: () => Navigator.pop(context, true),
          child: Text(
            l10n.translate('deskCloseSessionOk'),
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}
