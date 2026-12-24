import 'package:flutter/material.dart';

/// What takes the place of a part of the screen that failed to build: a calm
/// note with a short code, never a black page.
///
/// It must never fail in turn. On 24-12-2026 it did: put where a scrolling
/// list expects a sliver, its own box could not be attached, the failure was
/// caught INSIDE the note, which was then replaced by another note that
/// failed the same way — without end, until Android declared the app not
/// responding. While one note is being put in place, a failure therefore
/// gets the engine's plain leaf, which cannot hold a failure inside itself:
/// the error climbs to the first place that can show a box and stops there.
Widget fyErrorFallback(FlutterErrorDetails details) {
  if (_FallbackElement.mounting > 0) return _leaf(details);
  return _Fallback('${details.exception.runtimeType}');
}

Widget _leaf(FlutterErrorDetails details) => ErrorWidget.withDetails(message: '', error: null);

class _Fallback extends StatelessWidget {
  const _Fallback(this.code);
  final String code;

  @override
  StatelessElement createElement() => _FallbackElement(this);

  // No Directionality / MediaQuery / Theme is assumed above this widget.
  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Material(
          color: const Color(0xFFF2F3F6),
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline, size: 42, color: Color(0xFFAB0B27)),
                  const SizedBox(height: 12),
                  const Text('تعذّر عرض هذه الشاشة، حاول مرة أخرى',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontFamily: 'Cairo', fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xFF142430))),
                  const SizedBox(height: 6),
                  Text('الرمز: $code',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontFamily: 'Cairo', fontSize: 11, color: Color(0xFF6B7280))),
                ],
              ),
            ),
          ),
        ),
      );
}

class _FallbackElement extends StatelessElement {
  _FallbackElement(super.widget);

  static int mounting = 0;

  @override
  void mount(Element? parent, Object? newSlot) {
    mounting++;
    try {
      super.mount(parent, newSlot);
    } finally {
      mounting--;
    }
  }
}
