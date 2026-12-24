import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:image/image.dart' as im;
import 'package:image_picker/image_picker.dart';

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

/// The agreement's two pages (owner 21-12b: the new two-page agreement).
const agreementPageAssets = ['assets/images/agreement_p1.png', 'assets/images/agreement_p2.png'];

/// A page in PDF points (A4). Every position below was read from the
/// owner's document: the label each value follows and the line it sits on.
const _pageW = 595.276;
const _ink = Color(0xFF1C1C1C);
const _signInk = Color(0xFF12204D);

/// Where the signature goes on page 2: across the «التوقيع» line of the
/// marketer's box (the fingerprint box under it is not used online).
const agreementSignRect = Rect.fromLTWH(62, 619, 172, 79.5);

/// The pad has the same shape as the place on the page.
const signatureAspect = 172 / 79.5;

class AgreementData {
  const AgreementData({
    required this.number,
    required this.date,
    required this.name,
    required this.phone,
    required this.bank,
    required this.account,
    this.idType = '',
    this.idNumber = '',
    this.term = 'سنة واحدة',
    this.minPayout = '70',
    this.holder = '',
    this.companyRep = '',
    this.rateMobile = '',
    this.rateDesktop = '',
  });
  final String number, date, name, phone, bank, account, idType, idNumber, term, minPayout;

  /// New in the two-page agreement: the account holder («اسم المستلم»), who
  /// signs for the company («ويمثلها») and the two commission percents.
  final String holder, companyRep, rateMobile, rateDesktop;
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
    if ((l.last - p).distance < .35) return;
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

String pctText(dynamic v) {
  final n = num0(v);
  return n == n.roundToDouble() ? '${n.toInt()}%' : '$n%';
}

bool _latin(String s) => !RegExp(r'[\u0600-\u06FF]').hasMatch(s);

/// Writes [d] on the agreement's page [index] (0 = first, 1 = second, with
/// the signature); returns a PNG.
Future<Uint8List> composeAgreement({required ui.Image page, required AgreementData d, required SignatureInk ink, required Size padSize, int index = 0}) async {
  final k = page.width / _pageW;
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.drawImage(page, Offset.zero, Paint()..filterQuality = FilterQuality.none);

  // A value on its line: [right] is where it ends (just before its label),
  // or [center] for a blank inside a sentence. Same size as the labels (10
  // pt), a step heavier so typed values stand out from the printed text.
  void put(String text, double top, {double? right, double? center, double max = 200, FontWeight weight = FontWeight.w500}) {
    if (text.trim().isEmpty) return;
    var size = 10.0;
    late TextPainter tp;
    while (true) {
      tp = TextPainter(
        text: TextSpan(text: text, style: TextStyle(fontFamily: 'Cairo', fontSize: size * k, fontWeight: weight, color: _ink)),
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

  if (index == 0) {
    put(d.number, 100.6, right: 487, max: 172);
    put(d.date, 100.6, right: 251.5, max: 200);
    put(d.companyRep, 186.4, right: 503, max: 188);
    put(d.name, 165.6, right: 251, max: 196);
    put(d.phone, 187.2, right: 227, max: 172);
    put(d.idType, 208.7, right: 185.5, max: 130);
    put(d.idNumber, 230.3, right: 229, max: 174);
    put(d.term, 344.0, center: 435.5, max: 98);
    put(d.minPayout, 430.4, center: 520, max: 60);
    put(d.bank, 502.2, right: 502.5, max: 188);
    put(d.account, 502.2, right: 226, max: 180);
    put(d.holder.isEmpty ? d.name : d.holder, 525.3, right: 415, max: 366);
  } else {
    // The commission table: the percents the administration set for this
    // marketer replace the printed ones (same cells, same place).
    void cell(String pct, double top, Color bg) {
      if (pct.trim().isEmpty) return;
      c.drawRect(Rect.fromLTRB(108 * k, (top + 1.5) * k, 152 * k, (top + 19.5) * k), Paint()..color = bg);
      put('$pct%', top + 2.2, center: 129.4, max: 40, weight: FontWeight.w400);
    }

    cell(d.rateDesktop, 473.3, Colors.white);
    cell(d.rateMobile, 498.8, const Color(0xFFFAF7F8));
    put(d.name, 597.4, right: 251, max: 196);
    // Signed online: there is no fingerprint, so the marketer's «البصمة»
    // label and its dashed box are taken off the page (owner 18-12). The
    // company's stamp box is not touched.
    c.drawRect(Rect.fromLTRB(100 * k, 645 * k, 290 * k, 750 * k), Paint()..color = Colors.white);
    if (!ink.isEmpty && padSize.width > 0) {
      final r = agreementSignRect;
      final s = (r.width / padSize.width) < (r.height / padSize.height) ? r.width / padSize.width : r.height / padSize.height;
      final at = Offset(r.left + (r.width - padSize.width * s) / 2, r.top + (r.height - padSize.height * s) / 2) * k;
      // never thinner than a real pen on paper
      final w = (ink.width * s * k).clamp(1.6 * k / 2.78, 4.0 * k);
      paintSignature(c, SignatureInk(ink.strokes, width: w / (s * k)), k: s * k, at: at);
    }
  }

  final img = await rec.endRecording().toImage(page.width, page.height);
  final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  return bytes!.buffer.asUint8List();
}

Future<ui.Image> loadAgreementPage([int index = 0]) async {
  final data = await rootBundle.load(agreementPageAssets[index]);
  final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
  return (await codec.getNextFrame()).image;
}

/// One picture of the identity document is sent as it is; two are joined
/// one above the other into a single picture (JPEG), so the administration
/// sees the whole document beside the contract.
Future<Uint8List> joinIdPictures(List<Uint8List> pics) async {
  if (pics.length == 1) return pics.first;
  const w = 1400;
  final parts = <ui.Image>[];
  for (final b in pics) {
    final codec = await ui.instantiateImageCodec(b, targetWidth: w);
    parts.add((await codec.getNextFrame()).image);
  }
  const gap = 24;
  final h = parts.fold<int>(0, (a, i) => a + i.height) + gap * (parts.length - 1);
  final rec = ui.PictureRecorder();
  final c = Canvas(rec)..drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..color = Colors.white);
  var y = 0.0;
  for (final i in parts) {
    c.drawImage(i, Offset(0, y), Paint());
    y += i.height + gap;
  }
  final all = await rec.endRecording().toImage(w, h);
  final rgba = (await all.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
  for (final i in [...parts, all]) {
    i.dispose();
  }
  return compute(_jpeg, (rgba, w, h));
}

Uint8List _jpeg((Uint8List, int, int) a) =>
    im.encodeJpg(im.Image.fromBytes(width: a.$2, height: a.$3, bytes: a.$1.buffer, numChannels: 4), quality: 85);

/// The kinds of government document offered (the Arabic name is what is
/// written in the contract, whatever the app's language).
const idTypes = <(String, String)>[
  ('بطاقة شخصية', 'National ID card'),
  ('جواز سفر', 'Passport'),
  ('رخصة قيادة', 'Driving licence'),
  ('إقامة', 'Residence permit'),
  // Owner 24-12c.
  ('ضمانة تجارية', 'Commercial guarantee'),
  ('رقم جلوس ثالث ثانوي', 'Secondary school seat number'),
];

/// How many pictures a document needs (owner 24-12b): a passport has one
/// face (its data page); a card, a licence or a residence permit has two.
/// A commercial guarantee and a school seat-number slip are one sheet too.
const _oneFace = {'جواز سفر', 'ضمانة تجارية', 'رقم جلوس ثالث ثانوي'};
int idSides(String? type) => _oneFace.contains(type) ? 1 : 2;

/// What each of its pictures is called.
String idSideLabel(String? type, int side) =>
    idSides(type) == 1 ? (type == idTypes[1].$1 ? 'idPicPassport' : 'idPicOne') : (side == 1 ? 'idPicFront' : 'idPicBack');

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
          // Owner 18-12c: signing was hard. The pad sat in a scrolling
          // page, so the page took every stroke that moved up or down, and a
          // drag only began after the finger had travelled. Now the pad
          // claims the finger the moment it touches (the page cannot scroll
          // from inside it) and ink follows the raw touch from its first
          // point, with every sample the screen reports.
          return RawGestureDetector(
            behavior: HitTestBehavior.opaque,
            gestures: {
              EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(EagerGestureRecognizer.new, (_) {}),
            },
            child: Listener(
              key: const ValueKey('signature-pad'),
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) => controller.start(inside(e.localPosition)),
              onPointerMove: (e) => controller.extend(inside(e.localPosition)),
              onPointerUp: (_) => controller.end(),
              onPointerCancel: (_) => controller.end(),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: RepaintBoundary(child: CustomPaint(painter: _PadPainter(controller), size: size)),
              ),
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
Future<bool> openOnlineAgreement(BuildContext context, {@visibleForTesting List<Uint8List>? idPictures}) async =>
    await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => OnlineAgreementScreen(idPictures: idPictures))) ?? false;

class OnlineAgreementScreen extends ConsumerStatefulWidget {
  const OnlineAgreementScreen({super.key, this.idPictures});

  /// Tests only: identity pictures as if the camera had taken them.
  final List<Uint8List>? idPictures;
  @override
  ConsumerState<OnlineAgreementScreen> createState() => _OnlineAgreementScreenState();
}

class _OnlineAgreementScreenState extends ConsumerState<OnlineAgreementScreen> {
  late final _name = TextEditingController(text: str(ref.read(sessionProvider).partner['full_name']));
  final _bank = TextEditingController();
  final _account = TextEditingController();
  final _holder = TextEditingController();
  final _idNo = TextEditingController();
  String? _idType;
  late final _idPics = <int, Uint8List>{for (final (i, b) in (widget.idPictures ?? const <Uint8List>[]).indexed) i + 1: b};
  final _sign = SignatureController();
  Size _pad = Size.zero;
  int _step = 0;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _bank, _account, _holder, _idNo]) {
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
    } else if (_idType == null) {
      e = ref.tr('onlineNeedIdType');
    } else if (!RegExp(r'^[0-9A-Za-z\-/]{4,32}$').hasMatch(_idNo.text.replaceAll(' ', ''))) {
      e = ref.tr('onlineNeedIdNo');
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _error = e;
      if (e == null) _step = 1;
    });
  }

  /// Step 2 → 3: every face of the identity document (a passport: one
  /// picture; any other document: its front and its back).
  void _toSign() => setState(() {
        final need = idSides(_idType);
        final have = [for (var s = 1; s <= need; s++) if (_idPics[s] != null) s].length;
        _error = have == need ? null : ref.tr(need == 1 ? 'onlineNeedIdPic' : 'idNeedBoth');
        if (_error == null) _step = 2;
      });

  Future<void> _pickId(int slot, ImageSource src) async {
    Navigator.of(context).maybePop();
    try {
      final x = await ImagePicker().pickImage(source: src, maxWidth: 2000, imageQuality: 85);
      if (x == null) return;
      final b = await x.readAsBytes();
      if (mounted) {
        setState(() {
          _idPics[slot] = b;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  void _chooseId(int slot) => showModalBottomSheet<void>(
        context: context,
        backgroundColor: context.fy.surface,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (_) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(
                leading: const Ic(HugeIcons.strokeRoundedCamera01, color: Fy.primary),
                title: Text(ref.tr('takePhoto'), style: const TextStyle(fontWeight: FontWeight.w800)),
                onTap: () => _pickId(slot, ImageSource.camera),
              ),
              ListTile(
                leading: const Ic(HugeIcons.strokeRoundedImage01, color: Fy.primary),
                title: Text(ref.tr('fromGallery'), style: const TextStyle(fontWeight: FontWeight.w800)),
                onTap: () => _pickId(slot, ImageSource.gallery),
              ),
              if (_idPics[slot] != null)
                ListTile(
                  leading: const Icon(Icons.delete_outline_rounded, color: Fy.danger),
                  title: Text(ref.tr('signClear'), style: const TextStyle(fontWeight: FontWeight.w800, color: Fy.danger)),
                  onTap: () {
                    Navigator.of(context).maybePop();
                    setState(() => _idPics.remove(slot));
                  },
                ),
            ]),
          ),
        ),
      );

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
        'id_type': _idType,
        'id_number': _idNo.text.replaceAll(' ', ''),
        'holder_name': _holder.text.trim(),
      }));
      final day = DateTime.tryParse(str(r['date'])) ?? DateTime.now();
      String two(int n) => n.toString().padLeft(2, '0');
      final d = AgreementData(
        number: str(r['number']),
        date: '${two(day.day)}/${two(day.month)}/${day.year}',
        name: str(r['full_name'], _name.text.trim()),
        phone: str(r['phone'], str(ref.read(sessionProvider).partner['phone'])),
        bank: str(r['bank_name'], _bank.text.trim()),
        account: str(r['account_no'], _account.text.trim()),
        idType: _idType ?? '',
        idNumber: _idNo.text.replaceAll(' ', ''),
        minPayout: str(r['min_payout_usd'], '70'),
        holder: str(r['holder_name'], _holder.text.trim()),
        companyRep: str(r['company_rep']),
        rateMobile: str(r['rate_mobile']),
        rateDesktop: str(r['rate_desktop']),
      );
      final pages = <Uint8List>[];
      for (final i in const [0, 1]) {
        final page = await loadAgreementPage(i);
        pages.add(await composeAgreement(page: page, ink: _sign.ink, padSize: _pad, d: d, index: i));
        page.dispose();
      }
      // The identity document first (slot 3), then the agreement's second
      // page, its first page last: the request reaches the administration
      // only when it is complete.
      final ids = [for (var s = 1; s <= idSides(_idType); s++) ?_idPics[s]];
      final id = await joinIdPictures(ids);
      await api.upload('/partners/me/documents', {'slot': '3'}, id, 'identity.jpg');
      await api.upload('/partners/me/documents', {'slot': '2'}, pages[1], 'agreement-online-2.png');
      await api.upload('/partners/me/documents', {'slot': '1'}, pages[0], 'agreement-online-1.png');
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
        if (!did && !_busy && _step > 0) setState(() => _step--);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(ref.tr('onlineAgreement'), style: const TextStyle(fontWeight: FontWeight.w900)),
          leading: BackButton(onPressed: _busy ? null : () => _step > 0 ? setState(() => _step--) : Navigator.of(context).maybePop()),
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
              const SizedBox(height: 12),
              // New in the two-page agreement: «اسم المستلم (صاحب الحساب)».
              TextField(
                key: const ValueKey('online-holder'),
                controller: _holder,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(labelText: ref.tr('onlineHolder'), helperText: ref.tr('onlineHolderHint'), prefixIcon: const Icon(Icons.assignment_ind_outlined)),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: const ValueKey('online-id-type'),
                initialValue: _idType,
                isExpanded: true,
                decoration: InputDecoration(labelText: ref.tr('onlineIdType'), prefixIcon: const Icon(Icons.badge_outlined)),
                items: [for (final t in idTypes) DropdownMenuItem(value: t.$1, child: Text(ref.watch(localeProvider) == 'ar' ? t.$1 : t.$2))],
                onChanged: (v) => setState(() {
                  _idType = v;
                  if (idSides(v) == 1) _idPics.remove(2);
                }),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('online-id-no'),
                controller: _idNo,
                keyboardType: TextInputType.visiblePassword,
                textDirection: TextDirection.ltr,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _next(),
                decoration: InputDecoration(labelText: ref.tr('onlineIdNo'), prefixIcon: const Icon(Icons.pin_outlined)),
              ),
              const SizedBox(height: 16),
              Box(
                child: Column(children: [
                  KV(ref.tr('onlineTerm'), ref.tr('onlineTermValue')),
                  KV(ref.tr('onlineMin'), '70 \$'),
                  KV(ref.tr('onlineRates'), ref.tr('onlineRatesValue', {'m': pctText(map(ref.watch(sessionProvider).me['rates'])['mobile']), 'd': pctText(map(ref.watch(sessionProvider).me['rates'])['desktop'])})),
                ]),
              ),
            ] else if (_step == 1) ...[
              Text(ref.tr(idSides(_idType) == 1 ? (_idType == idTypes[1].$1 ? 'idHintOne' : 'idHintDoc') : 'idHintTwo'), style: TextStyle(color: p.text2, height: 1.6)),
              const SizedBox(height: 16),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (var slot = 1; slot <= idSides(_idType); slot++) ...[
                  if (slot == 2) const SizedBox(width: 12),
                  Flexible(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 260),
                      child: IdSlot(
                        key: ValueKey('online-id-pic-$slot'),
                        label: ref.tr(idSideLabel(_idType, slot)),
                        image: _idPics[slot],
                        onTap: () => _chooseId(slot),
                      ),
                    ),
                  ),
                ],
              ]),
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
              Btn(ref.tr('onlineNextId'), key: const ValueKey('online-next'), icon: HugeIcons.strokeRoundedArrowLeft01, onPressed: _next)
            else if (_step == 1)
              Btn(ref.tr('onlineNext'), key: const ValueKey('online-to-sign'), icon: HugeIcons.strokeRoundedSignature, onPressed: _toSign)
            else
              Btn(ref.tr('onlineSend'), key: const ValueKey('online-send'), icon: HugeIcons.strokeRoundedSent, busy: _busy, onPressed: _submit),
          ]),
        ),
      ),
    );
  }
}

/// One side of the identity document: empty, or its picture.
class IdSlot extends StatelessWidget {
  const IdSlot({super.key, required this.label, required this.image, required this.onTap, this.sent = false});
  final String label;
  final Uint8List? image;
  final VoidCallback? onTap;

  /// Already at the administration (the paper path sends it at once).
  final bool sent;
  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    final col = image != null || sent ? Fy.success : Fy.primary;
    return GestureDetector(
      onTap: onTap,
      child: AspectRatio(
        aspectRatio: 1.25,
        child: Container(
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: col.withValues(alpha: image != null ? .9 : .45), width: image != null ? 2 : 1.4),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: image != null
                ? Image.memory(image!, fit: BoxFit.cover)
                : Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Ic(sent ? HugeIcons.strokeRoundedFileValidation : HugeIcons.strokeRoundedCamera01, color: col, size: 28),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(label, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                    ),
                  ]),
          ),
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
