import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/shared/widgets/theme_reveal_overlay.dart';

/// Owner 16-12: the change of theme was slow and heavy on computers. The new
/// theme opens as a circle over the old picture: at the start the old
/// picture covers everything, at the end nothing of it is left.
void main() {
  testWidgets('the old picture is whole at 0, open around the press midway, gone at 1', (tester) async {
    tester.view.physicalSize = const Size(400, 300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late ui.Image shot;
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 400, 300), Paint()..color = const Color(0xFFFF0000));
      shot = await recorder.endRecording().toImage(400, 300);
    });
    addTearDown(shot.dispose);
    final progress = ValueNotifier<double>(0);
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(children: [
          const Positioned.fill(child: ColoredBox(color: Color(0xFF0000FF))),
          Positioned.fill(
            child: ThemeRevealOverlay(
              shot: shot,
              progress: _Listenable(progress),
              toLight: true,
              origin: const Offset(100, 100),
            ),
          ),
        ]),
      ),
    ));

    Future<(Color, Color)> look() async {
      late (Color, Color) seen;
      await tester.runAsync(() async {
        final box = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final image = await box.toImage();
        final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        Color at(int x, int y) {
          final i = (y * image.width + x) * 4;
          return Color.fromARGB(255, data.getUint8(i), data.getUint8(i + 1), data.getUint8(i + 2));
        }

        seen = (at(100, 100), at(395, 295));
        image.dispose();
      });
      return seen;
    }

    const old = Color(0xFFFF0000), fresh = Color(0xFF0000FF);
    expect(await look(), (old, old));
    progress.value = .5;
    await tester.pump();
    // The new theme shows where the screen was pressed; the far corner waits.
    expect(await look(), (fresh, old));
    progress.value = 1;
    await tester.pump();
    expect(await look(), (fresh, fresh));
  });
}

class _Listenable extends Animation<double> {
  final ValueNotifier<double> source;
  _Listenable(this.source);
  @override
  void addListener(VoidCallback listener) => source.addListener(listener);
  @override
  void removeListener(VoidCallback listener) => source.removeListener(listener);
  @override
  void addStatusListener(AnimationStatusListener listener) {}
  @override
  void removeStatusListener(AnimationStatusListener listener) {}
  @override
  AnimationStatus get status => AnimationStatus.forward;
  @override
  double get value => source.value;
}
