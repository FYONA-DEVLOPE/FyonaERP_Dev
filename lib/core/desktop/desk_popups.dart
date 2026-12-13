import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'desktop_edition.dart';

/// Every dialog of the app opens through here. Phones: Flutter's own
/// `showDialog`, unchanged. Computer (owner 13-12): the window springs open
/// quickly and softly instead of the plain fade, and — unless the caller
/// made it a must-answer dialog — it closes on a click in the empty area,
/// on Esc, and on Space when the keyboard is not on a field or a button.
Future<T?> showFyDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  Color? barrierColor,
  String? barrierLabel,
  bool useSafeArea = true,
  bool useRootNavigator = true,
  RouteSettings? routeSettings,
  Offset? anchorPoint,
  TraversalEdgeBehavior? traversalEdgeBehavior,
}) {
  if (!DesktopEdition.enabled) {
    return showDialog<T>(
      context: context,
      builder: builder,
      barrierDismissible: barrierDismissible,
      barrierColor: barrierColor,
      barrierLabel: barrierLabel,
      useSafeArea: useSafeArea,
      useRootNavigator: useRootNavigator,
      routeSettings: routeSettings,
      anchorPoint: anchorPoint,
      traversalEdgeBehavior: traversalEdgeBehavior,
    );
  }
  final themes = InheritedTheme.capture(
    from: context,
    to: Navigator.of(context, rootNavigator: useRootNavigator).context,
  );
  return Navigator.of(context, rootNavigator: useRootNavigator).push<T>(
    RawDialogRoute<T>(
      barrierDismissible: barrierDismissible,
      barrierColor: barrierColor ?? Colors.black54,
      barrierLabel:
          barrierLabel ??
          MaterialLocalizations.of(context).modalBarrierDismissLabel,
      transitionDuration: deskPopupIn,
      settings: routeSettings,
      anchorPoint: anchorPoint,
      traversalEdgeBehavior: traversalEdgeBehavior,
      pageBuilder: (ctx, _, _) {
        Widget page = themes.wrap(Builder(builder: builder));
        if (useSafeArea) page = SafeArea(child: page);
        return barrierDismissible ? DeskSpaceDismiss(child: page) : page;
      },
      transitionBuilder: deskPopupTransition,
    ),
  );
}

const deskPopupIn = Duration(milliseconds: 190);

/// Rises a little, grows from 94 % and clears — fast in, faster out.
Widget deskPopupTransition(
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondary,
  Widget child,
) {
  final curved = CurvedAnimation(
    parent: animation,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );
  return FadeTransition(
    opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
    child: SlideTransition(
      position: Tween(
        begin: const Offset(0, .025),
        end: Offset.zero,
      ).animate(curved),
      child: ScaleTransition(
        scale: Tween(begin: .94, end: 1.0).animate(curved),
        child: child,
      ),
    ),
  );
}

/// Bottom sheets: the phone's own on phones; on the computer the same sheet,
/// opening and closing quickly.
Future<T?> showFySheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  Color? backgroundColor,
  String? barrierLabel,
  double? elevation,
  ShapeBorder? shape,
  Clip? clipBehavior,
  BoxConstraints? constraints,
  Color? barrierColor,
  bool isScrollControlled = false,
  bool useRootNavigator = false,
  bool isDismissible = true,
  bool enableDrag = true,
  bool? showDragHandle,
  bool useSafeArea = false,
  RouteSettings? routeSettings,
  AnimationController? transitionAnimationController,
  Offset? anchorPoint,
  AnimationStyle? sheetAnimationStyle,
}) => showModalBottomSheet<T>(
  context: context,
  builder: !DesktopEdition.enabled || !isDismissible
      ? builder
      : (ctx) => DeskSpaceDismiss(child: Builder(builder: builder)),
  backgroundColor: backgroundColor,
  barrierLabel: barrierLabel,
  elevation: elevation,
  shape: shape,
  clipBehavior: clipBehavior,
  constraints: constraints,
  barrierColor: barrierColor,
  isScrollControlled: isScrollControlled,
  useRootNavigator: useRootNavigator,
  isDismissible: isDismissible,
  enableDrag: enableDrag,
  showDragHandle: showDragHandle,
  useSafeArea: useSafeArea,
  routeSettings: routeSettings,
  transitionAnimationController: transitionAnimationController,
  anchorPoint: anchorPoint,
  sheetAnimationStyle:
      sheetAnimationStyle ??
      (DesktopEdition.enabled && transitionAnimationController == null
          ? const AnimationStyle(
              duration: Duration(milliseconds: 230),
              reverseDuration: Duration(milliseconds: 160),
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            )
          : null),
);

/// Space closes the window on top when the keyboard is not typing in a field
/// and not standing on a button (there Space presses the button).
class DeskSpaceDismiss extends StatefulWidget {
  const DeskSpaceDismiss({super.key, required this.child});
  final Widget child;

  @override
  State<DeskSpaceDismiss> createState() => _DeskSpaceDismissState();
}

class _DeskSpaceDismissState extends State<DeskSpaceDismiss> {
  @override
  void initState() {
    super.initState();
    // Heard at the keyboard itself: with the focus on no control, a key
    // never travels through the widgets of the window.
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (!mounted ||
        event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.space) {
      return false;
    }
    // Only the window on top, and only when the keyboard stands on
    // nothing: in a field Space types, on a button Space presses it.
    if (ModalRoute.of(context)?.isCurrent != true) return false;
    final focus = FocusManager.instance.primaryFocus;
    if (focus != null && focus is! FocusScopeNode) return false;
    Navigator.of(context).maybePop();
    return true;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
