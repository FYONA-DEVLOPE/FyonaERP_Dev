import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/desktop/desk_popups.dart';

/// Owner 15-12: sheets were cut off in a computer window that is not
/// maximized. [DeskSheetFit] keeps a sheet whole in any window height.
void main() {
  Future<RenderDeskSheetFit> pump(WidgetTester tester, double room, Widget sheet,
      {double fraction = 1}) async {
    tester.view.physicalSize = const Size(1200, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: room, minWidth: 600, maxWidth: 600),
          child: DeskSheetFit(flexFraction: fraction, child: sheet),
        ),
      ),
    ));
    return tester.renderObject<RenderDeskSheetFit>(find.byType(DeskSheetFit));
  }

  Widget rigid(double height) => Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(height: height - 60),
        SizedBox(
            height: 60,
            child: ElevatedButton(
                key: const Key('save'), onPressed: () => taps++, child: const Text('save'))),
      ]);

  setUp(() => taps = 0);

  testWidgets('a sheet that fits is shown as it is, even above 9/16', (tester) async {
    final r = await pump(tester, 600, rigid(500), fraction: 9 / 16);
    expect(r.scale, 1);
    expect(r.size.height, 500);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a sheet taller than the window is drawn whole and its button works', (tester) async {
    final r = await pump(tester, 600, rigid(750));
    expect(tester.takeException(), isNull); // no overflow
    expect(r.scale, closeTo(600 / 750, .001));
    expect(r.size.height, 600);
    final button = tester.getRect(find.byKey(const Key('save')));
    final window = tester.getRect(find.byType(DeskSheetFit));
    expect(button.bottom, lessThanOrEqualTo(window.bottom + .5));
    expect(button.top, greaterThanOrEqualTo(window.top));
    await tester.tap(find.byKey(const Key('save')));
    expect(taps, 1);
  });

  testWidgets('a sheet that adapts by itself keeps the window limit', (tester) async {
    final list = Column(children: [
      Expanded(child: ListView(children: [for (var i = 0; i < 50; i++) Text('row $i')])),
    ]);
    var r = await pump(tester, 640, list);
    expect(r.scale, 1);
    expect(r.size.height, 640);
    r = await pump(tester, 640, list, fraction: 9 / 16);
    expect(r.scale, 1);
    expect(r.size.height, 360);
  });

  testWidgets('a tall window changes nothing', (tester) async {
    final r = await pump(tester, 1000, rigid(750));
    expect(r.scale, 1);
    expect(r.size.height, 750);
  });
}

var taps = 0;
