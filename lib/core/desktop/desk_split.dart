import 'package:flutter/material.dart';

import 'desktop_edition.dart';

/// Marks a child of a [DeskSplit] list as belonging to the narrow panel on
/// the computer (summary card, filters, action buttons). On a phone it is
/// just its [child].
class DeskSide extends StatelessWidget {
  const DeskSide({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// A page body that is one scrolling list on a phone and two panels on the
/// computer (owner 14-12: «the cards and buttons are huge and stretched
/// across the laptop — split the screen: one part for the buttons at a
/// sensible size, the tables beside it»).
///
/// Same widgets, same design; only the plan of the page changes. On the
/// computer the children wrapped in [DeskSide] stack in a narrow panel and
/// everything else (records, tables, lists) fills the wide panel at the
/// start side (the right in Arabic). [fill] replaces the wide panel's list
/// with one widget that takes the whole panel.
class DeskSplit extends StatelessWidget {
  const DeskSplit({
    super.key,
    required this.children,
    this.padding = const EdgeInsets.all(16),
    this.fill,
    this.controller,
    this.side,
  });

  /// Says which children go to the narrow panel, besides those wrapped in
  /// [DeskSide] (lets a page keep its list exactly as written).
  final bool Function(Widget child)? side;

  final List<Widget> children;
  final EdgeInsetsGeometry padding;
  final Widget? fill;
  final ScrollController? controller;

  /// Narrower than this the page keeps the phone plan.
  static const minWidth = 620.0;

  static bool active(BuildContext context, double width) =>
      DesktopEdition.enabled && width >= minWidth;

  static bool _gap(Widget w) => w is SizedBox && w.child == null;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      if (!active(context, box.maxWidth)) {
        return ListView(
          controller: controller,
          padding: padding,
          children: [
            for (final c in children) c,
          ],
        );
      }
      final side = <Widget>[];
      final main = <Widget>[];
      for (final c in children) {
        if (c is DeskSide || (!_gap(c) && (this.side?.call(c) ?? false))) {
          if (side.isNotEmpty) side.add(const SizedBox(height: 12));
          side.add(c is DeskSide ? c.child : c);
        } else {
          // No empty space left behind by a card that moved to the panel.
          if (_gap(c) && (main.isEmpty || _gap(main.last))) continue;
          main.add(c);
        }
      }
      while (main.isNotEmpty && _gap(main.last)) {
        main.removeLast();
      }
      final sideWidth = (box.maxWidth * .36).clamp(250.0, 340.0);
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1180),
          child: Row(
            key: const Key('desk-split'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: fill != null
                    ? Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 8, 12),
                        child: fill,
                      )
                    : ListView(
                        controller: controller,
                        padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 8, 16),
                        children: main,
                      ),
              ),
              SizedBox(
                width: sideWidth,
                child: ListView(
                  primary: false,
                  padding: const EdgeInsetsDirectional.fromSTEB(8, 12, 16, 16),
                  children: side,
                ),
              ),
            ],
          ),
        ),
      );
    });
  }
}
