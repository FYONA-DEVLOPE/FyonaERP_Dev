import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
  builder: !DesktopEdition.enabled
      ? builder
      : (ctx) {
          // Owner 15-12: sheets were cut off in a window that is not
          // maximized. A sheet is given the room it has on a phone and, when
          // the window is shorter than the sheet, drawn smaller to fit.
          final sheet = DeskSheetFit(
            flexFraction: isScrollControlled ? 1 : 9 / 16,
            child: Builder(builder: builder),
          );
          return isDismissible ? DeskSpaceDismiss(child: sheet) : sheet;
        },
  backgroundColor: backgroundColor,
  barrierLabel: barrierLabel,
  elevation: elevation,
  shape: shape,
  clipBehavior: clipBehavior,
  constraints: constraints,
  barrierColor: barrierColor,
  // Computer: the height limit is kept by [DeskSheetFit] itself.
  isScrollControlled: isScrollControlled || DesktopEdition.enabled,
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

/// Fits a bottom sheet into the window of the computer.
///
/// The sheets were designed for a phone's height; in a small window the
/// tall ones lost their last rows and buttons. The sheet is first laid out
/// with a phone's height ([designHeight]):
///  * it fits the window → shown as it is (also when it is taller than the
///    9/16 a plain sheet used to be cut at);
///  * it takes all the height it is given (a list, a draggable sheet) → it
///    adapts by itself, so it gets the window's own limit as before;
///  * it is taller than the window → drawn smaller, whole, from the bottom.
class DeskSheetFit extends SingleChildRenderObjectWidget {
  const DeskSheetFit({super.key, required this.flexFraction, super.child});

  /// The share of the window a self-adapting sheet may take.
  final double flexFraction;

  static const designHeight = 860.0;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderDeskSheetFit(flexFraction);

  @override
  void updateRenderObject(BuildContext context, RenderDeskSheetFit renderObject) {
    renderObject.flexFraction = flexFraction;
  }
}

class RenderDeskSheetFit extends RenderProxyBox {
  RenderDeskSheetFit(this._flexFraction);

  double _flexFraction;
  set flexFraction(double v) {
    if (v == _flexFraction) return;
    _flexFraction = v;
    markNeedsLayout();
  }

  double _scale = 1;
  Size _laid = Size.zero;

  /// How much smaller the sheet is drawn (1 = as laid out).
  double get scale => _scale;

  @override
  void performLayout() {
    final c = constraints;
    final box = child;
    _scale = 1;
    if (box == null || !c.maxHeight.isFinite || c.maxHeight <= 0) {
      super.performLayout();
      return;
    }
    final room = c.maxHeight;
    final design = math.max(room, DeskSheetFit.designHeight);
    box.layout(c.copyWith(minHeight: 0, maxHeight: design), parentUsesSize: true);
    var h = box.size.height;
    if (h >= design - .5 && design > room * _flexFraction) {
      // Takes whatever it is given: it adapts to the window by itself.
      box.layout(
        c.copyWith(minHeight: 0, maxHeight: room * _flexFraction),
        parentUsesSize: true,
      );
      h = box.size.height;
    }
    _laid = box.size;
    if (h <= room + .5) {
      size = c.constrain(box.size);
      return;
    }
    _scale = room / h;
    size = c.constrain(Size(box.size.width, room));
  }

  Matrix4 get _matrix {
    // Drawn smaller around the bottom centre (where a sheet sits).
    final dx = (size.width - _laid.width * _scale) / 2;
    final dy = size.height - _laid.height * _scale;
    return Matrix4.identity()
      ..translateByDouble(dx, dy, 0, 1)
      ..scaleByDouble(_scale, _scale, 1, 1);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final box = child;
    if (box == null) return;
    if (_scale == 1) {
      context.paintChild(box, offset);
      return;
    }
    layer = context.pushTransform(
      needsCompositing,
      offset,
      _matrix,
      (ctx, o) => ctx.paintChild(box, o),
      oldLayer: layer is TransformLayer ? layer as TransformLayer : null,
    );
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final box = child;
    if (box == null) return false;
    if (_scale == 1) return box.hitTest(result, position: position);
    return result.addWithPaintTransform(
      transform: _matrix,
      position: position,
      hitTest: (r, p) => box.hitTest(r, position: p),
    );
  }

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    if (_scale != 1) transform.multiply(_matrix);
  }

  @override
  double computeMinIntrinsicHeight(double width) => 0;
}
