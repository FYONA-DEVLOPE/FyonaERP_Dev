import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/ui.dart';

/// Online agreement (owner 18-12): instead of photographing a paper
/// contract the marketer types his name, his bank and its account, signs on
/// the screen, and the app writes all of it on the company's contract page
/// (the page itself is never redrawn: it is the owner's own document as a
/// picture, and only the blank lines are filled, in its own Cairo font).
///
/// The term (one year) and the payout limit (70 $) are set by the server.

const agreementPageAsset = 'assets/images/agreement_online.png';

/// The contract page in PDF points (A4). Every position below was read from
/// the owner's document: the label each value follows and the line it sits on.
const _pageW = 595.276;
const _ink = Color(0xFF1C1C1C);
const _signInk = Color(0xFF12204D);

/// Where the signature goes: on the «التوقيع» line, beside the fingerprint box.
const agreementSignRect = Rect.fromLTWH(46, 731, 106, 49);

/// The pad has the same shape as the place on the page.
const signatureAspect = 106 / 49;

class AgreementData {
  const AgreementData({
    required this.number,
    required this.date,
    required this.name,
    required this.phone,
    required this.bank,
    required this.account,
    this.term = 'سنة واحدة',
    this.minPayout = '70',
  });
  final String number, date, name, phone, bank, account, term, minPayout;
}

/// One state of the signature: its strokes (in pad coordinates) and pen width.
class SignatureInk {
  const SignatureInk(this.strokes, {this.width = 2.6, this.smooth = false});
  final List<List<Offset>> strokes;
  final double width;
  final bool smooth;
  bool get isEmpty => strokes.every((s) => s.isEmpty);
}

/// Strokes with step back / step forward / clear / tidy-up, each one a step.
class SignatureController extends ChangeNotifier {
  final _history = <SignatureInk>[const SignatureInk([])];
  int _at = 0;
  List<Offset>? _live;

  SignatureInk get ink => _history[_at];
  List<Offset>? get live => _live;
  bool get isEmpty => ink.isEmpty && (_live == null || _live!.isEmpty);
  bool get canUndo => _at > 0;
  bool get canRedo => _at < _history.length - 1;
  bool get canEnhance => !ink.isEmpty && !ink.smooth;

  void _push(SignatureInk s) {
    _history.removeRange(_at + 1, _history.length);
    _history.add(s);
    _at = _history.length - 1;
    notifyListeners();
  }

  void start(Offset p) {
    _live = [p];
    notifyListeners();
  }

  void extend(Offset p) {
    final l = _live;
    if (l == null) return;
    if ((l.last - p).distance < .8) return;
    l.add(p);
    notifyListeners();
  }

  void end() {
    final l = _live;
    _live = null;
    if (l == null || l.isEmpty) return notifyListeners();
    // A new stroke after a tidy-up keeps the tidy pen but is raw again.
    _push(SignatureInk([...ink.strokes, List.unmodifiable(l)], width: ink.width));
  }

  void undo() {
    if (!canUndo) return;
    _at--;
    notifyListeners();
  }

  void redo() {
    if (!canRedo) return;
    _at++;
    notifyListeners();
  }

  void clear() {
    if (ink.isEmpty) return;
    _push(const SignatureInk([]));
  }

  /// «تحسين التوقيع»: removes the hand's tremble and rounds the corners.
  void enhance() {
    if (!canEnhance) return;
    _push(SignatureInk([for (final s in ink.strokes) smoothStroke(s)], width: 3.0, smooth: true));
  }
}

/// Drops points closer than 2 px, then cuts corners twice (Chaikin): the
/// line keeps its shape and loses its jitter. End points never move.
List<Offset> smoothStroke(List<Offset> s) {
  if (s.length < 3) return s;
  var pts = <Offset>[s.first];
  for (final p in s.skip(1)) {
    if ((p - pts.last).distance >= 2) pts.add(p);
  }
  if (pts.last != s.last) pts.add(s.last);
  for (var round = 0; round < 2 && pts.length >= 3; round++) {
    final out = <Offset>[pts.first];
    for (var i = 0; i < pts.length - 1; i++) {
      final a = pts[i], b = pts[i + 1];
      out
        ..add(Offset.lerp(a, b, .25)!)
        ..add(Offset.lerp(a, b, .75)!);
    }
    out.add(pts.last);
    pts = out;
  }
  return pts;
}

/// Paints strokes scaled by [k] (pad → target), as rounded curves.
void paintSignature(Canvas c, SignatureInk ink, {double k = 1, Offset at = Offset.zero, List<Offset>? live, Color color = _signInk}) {
  final pen = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = ink.width * k
    ..isAntiAlias = true;
  for (final s in [...ink.strokes, ?live]) {
    if (s.isEmpty) continue;
    Offset m(Offset p) => at + p * k;
    if (s.length == 1) {
      c.drawCircle(m(s.first), pen.strokeWidth / 2, Paint()..color = color);
      continue;
    }
    final path = Path()..moveTo(m(s.first).dx, m(s.first).dy);
    for (var i = 1; i < s.length - 1; i++) {
      final mid = (m(s[i]) + m(s[i + 1])) / 2;
      path.quadraticBezierTo(m(s[i]).dx, m(s[i]).dy, mid.dx, mid.dy);
    }
    path.lineTo(m(s.last).dx, m(s.last).dy);
    c.drawPath(path, pen);
  }
}

bool _latin(String s) => !RegExp(r'[\u0600-\u06FF]').hasMatch(s);

/// Writes [d] and the signature on the contract [page]; returns a PNG.
Future<Uint8List> composeAgreement({required ui.Image page, required AgreementData d, required SignatureInk ink, required Size padSize}) async {
  final k = page.width / _pageW;
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.drawImage(page, Offset.zero, Paint()..filterQuality = FilterQuality.none);

  // A value on its line: [right] is where it ends (just before its label),
  // or [center] for a blank inside a sentence. Same size as the labels (10
  // pt), a step heavier so typed values stand out from the printed text.
  void put(String text, double top, {double? right, double? center, double max = 200}) {
    if (text.trim().isEmpty) return;
    var size = 10.0;
    late TextPainter tp;
    while (true) {
      tp = TextPainter(
        text: TextSpan(text: text, style: TextStyle(fontFamily: 'Cairo', fontSize: size * k, fontWeight: FontWeight.w500, color: _ink)),
        textDirection: _latin(text) ? TextDirection.ltr : TextDirection.rtl,
        maxLines: 1,
      )..layout();
      if (tp.width <= max * k || size <= 6) break;
      size -= .5;
    }
    final x = center != null ? center * k - tp.width / 2 : right! * k - tp.width;
    // smaller text keeps the same baseline as the label
    final y = (top - 1.2) * k + (10 - size) * k * 1.25;
    tp.paint(c, Offset(x, y));
  }

  put(d.number, 84.77, right: 501.5, max: 190);
  put(d.date, 84.77, right: 255, max: 190);
  put(d.name, 138.03, right: 254, max: 205);
  put(d.phone, 151.82, right: 232, max: 180);
  put(d.term, 253.82, center: 450, max: 95);
  put(d.minPayout, 301.90, center: 188.8, max: 60);
  put(d.bank, 351.83, right: 516, max: 220);
  put(d.account, 351.83, right: 232, max: 185);
  put(d.name, 368.13, right: 436.5, max: 380);
  put(d.name, 714.15, right: 254, max: 205);

  if (!ink.isEmpty && padSize.width > 0) {
    final r = agreementSignRect;
    final s = (r.width / padSize.width) < (r.height / padSize.height) ? r.width / padSize.width : r.height / padSize.height;
    final at = Offset(r.left + (r.width - padSize.width * s) / 2, r.top + (r.height - padSize.height * s) / 2) * k;
    // never thinner than a real pen on paper
    final w = (ink.width * s * k).clamp(1.6 * k / 2.78, 4.0 * k);
    paintSignature(c, SignatureInk(ink.strokes, width: w / (s * k)), k: s * k, at: at);
  }

  final img = await rec.endRecording().toImage(page.width, page.height);
  final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  return bytes!.buffer.asUint8List();
}

Future<ui.Image> loadAgreementPage() async {
  final data = await rootBundle.load(agreementPageAsset);
  final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
  return (await codec.getNextFrame()).image;
}

/// The white pad the marketer signs on.
class SignaturePad extends StatelessWidget {
  const SignaturePad({super.key, required this.controller, required this.onSize});
  final SignatureController controller;
  final ValueChanged<Size> onSize;
  @override
  Widget build(BuildContext context) => AspectRatio(
        aspectRatio: signatureAspect,
        child: LayoutBuilder(builder: (context, box) {
          final size = Size(box.maxWidth, box.maxHeight);
          onSize(size);
          Offset inside(Offset p) => Offset(p.dx.clamp(0, size.width), p.dy.clamp(0, size.height));
          return GestureDetector(
            key: const ValueKey('signature-pad'),
            behavior: HitTestBehavior.opaque,
            onPanStart: (e) => controller.start(inside(e.localPosition)),
            onPanUpdate: (e) => controller.extend(inside(e.localPosition)),
            onPanEnd: (_) => controller.end(),
            onPanCancel: controller.end,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: CustomPaint(painter: _PadPainter(controller), size: size),
            ),
          );
        }),
      );
}

class _PadPainter extends CustomPainter {
  _PadPainter(this.c) : super(repaint: c);
  final SignatureController c;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    // the line of the contract, where it crosses the signature place
    final y = size.height * .22;
    canvas.drawLine(Offset(size.width * .06, y), Offset(size.width * .94, y), Paint()..color = const Color(0x33000000)..strokeWidth = 1);
    paintSignature(canvas, c.ink, live: c.live);
  }

  @override
  bool shouldRepaint(_PadPainter old) => true;
}

/// Opens the online agreement; true when the signed contract reached the
/// administration.
Future<bool> openOnlineAgreement(BuildContext context) async =>
    await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const OnlineAgreementScreen())) ?? false;

class OnlineAgreementScreen extends ConsumerStatefulWidget {
  const OnlineAgreementScreen({super.key});
  @override
  ConsumerState<OnlineAgreementScreen> createState() => _OnlineAgreementScreenState();
}

class _OnlineAgreementScreenState extends ConsumerState<OnlineAgreementScreen> {
  late final _name = TextEditingController(text: str(ref.read(sessionProvider).partner['full_name']));
  final _bank = TextEditingController();
  final _account = TextEditingController();
  final _sign = SignatureController();
  Size _pad = Size.zero;
  int _step = 0;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _bank, _account]) {
      c.dispose();
    }
    _sign.dispose();
    super.dispose();
  }

  void _next() {
    final name = _name.text.trim(), bank = _bank.text.trim(), acc = _account.text.replaceAll(' ', '');
    String? e;
    if (name.length < 3) {
      e = ref.tr('onlineNeedName');
    } else if (bank.length < 2) {
      e = ref.tr('onlineNeedBank');
    } else if (!RegExp(r'^[0-9A-Za-z+\-]{3,64}$').hasMatch(acc)) {
      e = ref.tr('onlineNeedAccount');
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _error = e;
      if (e == null) _step = 1;
    });
  }

  Future<void> _submit() async {
    if (_sign.isEmpty) return setState(() => _error = ref.tr('onlineNeedSignature'));
    setState(() {
      _busy = true;
      _error = null;
    });
    final api = ref.read(apiProvider);
    try {
      final r = map(await api.post('/partners/me/agreement-online', {
        'full_name': _name.text.trim(),
        'bank_name': _bank.text.trim(),
        'account_no': _account.text.replaceAll(' ', ''),
      }));
      final day = DateTime.tryParse(str(r['date'])) ?? DateTime.now();
      String two(int n) => n.toString().padLeft(2, '0');
      final page = await loadAgreementPage();
      final png = await composeAgreement(
        page: page,
        ink: _sign.ink,
        padSize: _pad,
        d: AgreementData(
          number: str(r['number']),
          date: '${two(day.day)}/${two(day.month)}/${day.year}',
          name: str(r['full_name'], _name.text.trim()),
          phone: str(r['phone'], str(ref.read(sessionProvider).partner['phone'])),
          bank: str(r['bank_name'], _bank.text.trim()),
          account: str(r['account_no'], _account.text.trim()),
          minPayout: str(r['min_payout_usd'], '70'),
        ),
      );
      page.dispose();
      await api.upload('/partners/me/documents', {'slot': '1'}, png, 'agreement-online.png');
      HapticFeedback.mediumImpact();
      if (mounted) Navigator.of(context).pop(true);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    return PopScope(
      canPop: _step == 0 && !_busy,
      onPopInvokedWithResult: (did, _) {
        if (!did && !_busy && _step == 1) setState(() => _step = 0);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(ref.tr('onlineAgreement'), style: const TextStyle(fontWeight: FontWeight.w900)),
          leading: BackButton(onPressed: _busy ? null : () => _step == 1 ? setState(() => _step = 0) : Navigator.of(context).maybePop()),
        ),
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.fromLTRB(22, 10, 22, 26), children: [
            if (_step == 0) ...[
              Text(ref.tr('onlineIntro'), style: TextStyle(color: p.text2, height: 1.6)),
              const SizedBox(height: 16),
              TextField(
                key: const ValueKey('online-name'),
                controller: _name,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(labelText: ref.tr('onlineName'), prefixIcon: const Icon(Icons.person_outline)),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('online-bank'),
                controller: _bank,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(labelText: ref.tr('onlineBank'), prefixIcon: const Icon(Icons.account_balance_outlined)),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('online-account'),
                controller: _account,
                keyboardType: TextInputType.visiblePassword,
                textDirection: TextDirection.ltr,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _next(),
                decoration: InputDecoration(labelText: ref.tr('onlineAccount'), prefixIcon: const Icon(Icons.numbers)),
              ),
              const SizedBox(height: 16),
              Box(
                child: Column(children: [
                  KV(ref.tr('onlineTerm'), ref.tr('onlineTermValue')),
                  KV(ref.tr('onlineMin'), '70 \$'),
                ]),
              ),
            ] else ...[
              Text(ref.tr('onlineSignHint'), style: TextStyle(color: p.text2, height: 1.6)),
              const SizedBox(height: 14),
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Fy.primary.withValues(alpha: .55), width: 1.6),
                  boxShadow: [BoxShadow(color: Fy.primary.withValues(alpha: .14), blurRadius: 16, offset: const Offset(0, 6))],
                ),
                padding: const EdgeInsets.all(2),
                child: SignaturePad(controller: _sign, onSize: (s) => _pad = s),
              ),
              const SizedBox(height: 12),
              ListenableBuilder(
                listenable: _sign,
                builder: (_, _) => Row(children: [
                  _Tool(key: const ValueKey('sign-undo'), icon: Icons.undo_rounded, label: ref.tr('signUndo'), onTap: _sign.canUndo ? _sign.undo : null),
                  _Tool(key: const ValueKey('sign-redo'), icon: Icons.redo_rounded, label: ref.tr('signRedo'), onTap: _sign.canRedo ? _sign.redo : null),
                  _Tool(key: const ValueKey('sign-enhance'), icon: Icons.gesture_rounded, label: ref.tr('signEnhance'), onTap: _sign.canEnhance ? _sign.enhance : null),
                  _Tool(key: const ValueKey('sign-clear'), icon: Icons.delete_outline_rounded, label: ref.tr('signClear'), danger: true, onTap: _sign.ink.isEmpty ? null : _sign.clear),
                ]),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: Fy.danger, fontWeight: FontWeight.w700)),
            ],
            const SizedBox(height: 20),
            if (_step == 0)
              Btn(ref.tr('onlineNext'), key: const ValueKey('online-next'), icon: HugeIcons.strokeRoundedSignature, onPressed: _next)
            else
              Btn(ref.tr('onlineSend'), key: const ValueKey('online-send'), icon: HugeIcons.strokeRoundedSent, busy: _busy, onPressed: _submit),
          ]),
        ),
      ),
    );
  }
}

class _Tool extends StatelessWidget {
  const _Tool({super.key, required this.icon, required this.label, this.onTap, this.danger = false});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool danger;
  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    final col = danger ? Fy.danger : p.text;
    return Expanded(
      child: Opacity(
        opacity: onTap == null ? .38 : 1,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: Material(
            color: p.surface2,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onTap == null
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      onTap!();
                    },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, size: 21, color: col),
                  const SizedBox(height: 3),
                  FittedBox(fit: BoxFit.scaleDown, child: Text(label, style: TextStyle(color: col, fontWeight: FontWeight.w800, fontSize: 11.5))),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
