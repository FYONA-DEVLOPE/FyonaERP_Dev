import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:image_picker/image_picker.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/push.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/fyona_refresh.dart';
import '../widgets/ui.dart';
import '../widgets/sponsor_field.dart';
import 'location.dart';
import 'online_agreement.dart';

/// After sign-up (owner 17-12d): first one picture of the agreement — no
/// account is approved without it — then a waiting room until the
/// administration decides. Also: not accepted · suspended (with the reason).
class StatusScreen extends ConsumerStatefulWidget {
  const StatusScreen({super.key});
  @override
  ConsumerState<StatusScreen> createState() => _StatusScreenState();
}

class _StatusScreenState extends ConsumerState<StatusScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat(reverse: true);
  bool _busy = false;

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() => _busy = true);
    try {
      await ref.read(sessionProvider.notifier).reload();
    } catch (_) {}
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    // An approval notification refreshes this screen by itself.
    ref.listen(pushTickProvider, (_, _) => _refresh());
    final s = ref.watch(sessionProvider);
    final p = s.partner;
    // Owner 21-12b: first where he works (country, governorate, areas)…
    if (s.stage == Stage.pending && map(s.me['location']).isEmpty) {
      return LocationScreen(
        onboarding: true,
        header: JoinSteps(active: 1, labels: joinStepLabels(ref)),
        onSaved: _refresh,
      );
    }
    // …then the agreement: its two pages as two pictures.
    // Owner 24-12b: his identity document too, on paper as online.
    final noIdentity = p['incomplete'] == true && s.me['identity'] == false;
    if (s.stage == Stage.pending && (num0(s.me['agreement_pages'] ?? s.me['documents']) < 2 || noIdentity)) {
      return AgreementUploadScreen(onDone: _refresh);
    }
    if (s.stage == Stage.pending) {
      return _WaitingRoom(busy: _busy, onRefresh: _refresh);
    }
    final (HIcon icon, String title, String body) = switch (s.stage) {
      Stage.suspended => (HugeIcons.strokeRoundedUserBlock01, ref.tr('suspendedTitle'), str(p['suspend_reason'])),
      _ => (HugeIcons.strokeRoundedCancelCircle, ref.tr('rejectedTitle'), str(p['reject_reason'])),
    };
    const color = Fy.danger;
    return Scaffold(
      body: SafeArea(
        child: FyonaRefresh(
          onRefresh: _refresh,
          color: Fy.primary,
          child: ListView(padding: const EdgeInsets.fromLTRB(24, 40, 24, 24), children: [
            Center(
              child: AnimatedBuilder(
                animation: _pulse,
                builder: (_, _) => Container(
                  width: 120,
                  height: 120,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color.withValues(alpha: .1 + .08 * _pulse.value),
                    boxShadow: [BoxShadow(color: color.withValues(alpha: .25 * _pulse.value), blurRadius: 30, spreadRadius: 4 * _pulse.value)],
                  ),
                  child: Center(child: Ic(icon, size: 54, color: color)),
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
            const SizedBox(height: 10),
            if (body.isNotEmpty) Box(child: KV(ref.tr('reason'), body)),
            const SizedBox(height: 18),
            Box(
              child: Column(children: [
                KV(ref.tr('fullName'), str(p['full_name'])),
                KV(ref.tr('phone'), str(p['phone']), ltr: true),
              ]),
            ),
            const SizedBox(height: 22),
            Btn(ref.tr('checkAgain'), icon: HugeIcons.strokeRoundedRefresh, busy: _busy, onPressed: _refresh),
            const SizedBox(height: 10),
            Btn(ref.tr('logout'), kind: BtnKind.ghost, onPressed: () => ref.read(sessionProvider.notifier).signOut()),
          ]),
        ),
      ),
    );
  }
}

List<String> joinStepLabels(WidgetRef ref) => [ref.tr('stepAccount'), ref.tr('stepLocation'), ref.tr('stepAgreement'), ref.tr('stepReview')];

/// Step 3 of joining: the signed agreement, page 1 and page 2, as pictures.
class AgreementUploadScreen extends ConsumerStatefulWidget {
  const AgreementUploadScreen({super.key, required this.onDone});
  final Future<void> Function() onDone;
  @override
  ConsumerState<AgreementUploadScreen> createState() => _AgreementUploadScreenState();
}

class _AgreementUploadScreenState extends ConsumerState<AgreementUploadScreen> {
  final _pics = <int, Uint8List>{};
  final _names = <int, String>{};
  final _sent = <int>{};
  final _sponsor = GlobalKey<SponsorFieldState>();
  int? _sending;
  String? _error;
  // The identity document (owner 24-12b): asked for BEFORE the agreement's
  // pictures — one picture for a passport, front and back for the rest.
  String? _idType;
  final _idPics = <int, Uint8List>{};
  bool _idSending = false;
  bool get _idSent => _sent.contains(3);

  Future<void> _pickId(int side, ImageSource src) async {
    Navigator.of(context).maybePop();
    try {
      final x = await ImagePicker().pickImage(source: src, maxWidth: 2000, imageQuality: 85);
      if (x == null) return;
      final b = await x.readAsBytes();
      if (!mounted) return;
      setState(() {
        _idPics[side] = b;
        _sent.remove(3);
        _error = null;
      });
      await _sendId();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  /// Sends the document once every face it has is photographed.
  Future<void> _sendId() async {
    final need = idSides(_idType);
    final pics = [for (var s = 1; s <= need; s++) ?_idPics[s]];
    if (_idType == null || pics.length < need) return;
    setState(() => _idSending = true);
    try {
      final one = await joinIdPictures(pics);
      await ref.read(apiProvider).upload('/partners/me/documents', {'slot': '3', 'id_type': _idType!}, one, 'identity.jpg');
      HapticFeedback.lightImpact();
      if (mounted) setState(() => _sent.add(3));
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _idSending = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Pages already sent earlier (app closed half-way) count as done.
  Future<void> _load() async {
    try {
      final r = map(await ref.read(apiProvider).get('/partners/me/documents'));
      if (!mounted) return;
      setState(() => _sent.addAll([for (final d in maps(r['items'])) num0(d['slot']).toInt()]));
    } catch (_) {}
  }

  Future<void> _pick(int slot, ImageSource src) async {
    Navigator.of(context).maybePop();
    try {
      final x = await ImagePicker().pickImage(source: src, maxWidth: 2400, imageQuality: 85);
      if (x == null) return;
      final b = await x.readAsBytes();
      if (!mounted) return;
      setState(() {
        _pics[slot] = b;
        _names[slot] = x.name.isEmpty ? 'agreement-$slot.jpg' : x.name;
        _sent.remove(slot);
        _error = null;
      });
      await _send(slot);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _send(int slot) async {
    final b = _pics[slot];
    if (b == null) return;
    setState(() => _sending = slot);
    try {
      await ref.read(apiProvider).upload('/partners/me/documents', {'slot': '$slot'}, b, _names[slot]!);
      HapticFeedback.lightImpact();
      if (mounted) setState(() => _sent.add(slot));
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _sending = null);
    }
  }

  void _choose(int slot, {bool identity = false}) => showModalBottomSheet<void>(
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
                onTap: () => identity ? _pickId(slot, ImageSource.camera) : _pick(slot, ImageSource.camera),
              ),
              ListTile(
                leading: const Ic(HugeIcons.strokeRoundedImage01, color: Fy.primary),
                title: Text(ref.tr('fromGallery'), style: const TextStyle(fontWeight: FontWeight.w800)),
                onTap: () => identity ? _pickId(slot, ImageSource.gallery) : _pick(slot, ImageSource.gallery),
              ),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    final done = _sent.contains(1) && _sent.contains(2) && _idSent;
    final idle = _sending == null && !_idSending;
    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(22, 22, 22, 26), children: [
          JoinSteps(active: 2, labels: joinStepLabels(ref)),
          const SizedBox(height: 22),
          // First his identity document, then the agreement's pictures.
          Text(ref.tr('identityTitle'), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          Text(ref.tr('identityBody'), style: TextStyle(color: p.text2, height: 1.6)),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            key: const ValueKey('identity-type'),
            initialValue: _idType,
            isExpanded: true,
            decoration: InputDecoration(labelText: ref.tr('onlineIdType'), prefixIcon: const Icon(Icons.badge_outlined)),
            items: [for (final t in idTypes) DropdownMenuItem(value: t.$1, child: Text(ref.watch(localeProvider) == 'ar' ? t.$1 : t.$2))],
            onChanged: idle
                ? (v) {
                    setState(() {
                      _idType = v;
                      if (idSides(v) == 1) _idPics.remove(2);
                      if (_idPics.isNotEmpty) _sent.remove(3);
                      _error = null;
                    });
                    _sendId();
                  }
                : null,
          ),
          if (_idType != null) ...[
            const SizedBox(height: 12),
            Stack(alignment: Alignment.center, children: [
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (var side = 1; side <= idSides(_idType); side++) ...[
                  if (side == 2) const SizedBox(width: 12),
                  Flexible(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 260),
                      child: IdSlot(
                        key: ValueKey('identity-$side'),
                        label: ref.tr(idSideLabel(_idType, side)),
                        image: _idPics[side],
                        sent: _idSent,
                        onTap: idle ? () => _choose(side, identity: true) : null,
                      ),
                    ),
                  ),
                ],
              ]),
              if (_idSending) const CircularProgressIndicator(),
            ]),
          ],
          if (_idSent) ...[
            const SizedBox(height: 10),
            Row(key: const ValueKey('identity-sent'), children: [
              const Icon(Icons.check_circle_rounded, color: Fy.success, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text(ref.tr('identitySent'), style: const TextStyle(color: Fy.success, fontWeight: FontWeight.w800))),
            ]),
          ],
          const SizedBox(height: 24),
          Text(ref.tr('agreementTitle'), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          Text(ref.tr('agreementBody'), style: TextStyle(color: p.text2, height: 1.6)),
          const SizedBox(height: 18),
          // Owner 21-12b: the agreement is two pages — one picture of each.
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final slot in const [1, 2]) ...[
              if (slot == 2) const SizedBox(width: 12),
              Expanded(
                child: _PageSlot(
                  key: ValueKey('agreement-$slot'),
                  label: ref.tr(slot == 1 ? 'agreementPage1' : 'agreementPage2'),
                  image: _pics[slot],
                  sent: _sent.contains(slot),
                  sending: _sending == slot,
                  onTap: !idle
                      ? null
                      : _idSent
                          ? () => _choose(slot)
                          : () => setState(() => _error = ref.tr('identityFirst')),
                ),
              ),
            ],
          ]),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: Fy.danger, fontWeight: FontWeight.w700)),
          ],
          const SizedBox(height: 18),
          // Owner 18-12: the agreement can be filled and signed in the app.
          Center(child: Text(ref.tr('onlineOr'), style: TextStyle(color: p.text3, fontWeight: FontWeight.w700, fontSize: 12.5))),
          const SizedBox(height: 8),
          Btn(ref.tr('onlineAgreement'), key: const ValueKey('agreement-online'), kind: BtnKind.ghost, icon: HugeIcons.strokeRoundedSignature,
              onPressed: !idle
                  ? null
                  : () async {
                      if (!(await _sponsor.currentState?.flush() ?? true) || !context.mounted) return;
                      if (!await openOnlineAgreement(context) || !mounted) return;
                      setState(() => _sent.addAll(const [1, 2, 3]));
                      await widget.onDone();
                    }),
          const SizedBox(height: 18),
          // Owner 21-12: the number of the marketer he joined through.
          SponsorField(key: _sponsor),
          const SizedBox(height: 14),
          Btn(ref.tr('sendForReview'), icon: HugeIcons.strokeRoundedSent, onPressed: done
              ? () async {
                  if (await _sponsor.currentState?.flush() ?? true) await widget.onDone();
                }
              : null),
          const SizedBox(height: 10),
          Btn(ref.tr('logout'), kind: BtnKind.ghost, onPressed: () => ref.read(sessionProvider.notifier).signOut()),
        ]),
      ),
    );
  }
}

class _PageSlot extends StatelessWidget {
  const _PageSlot({super.key, required this.label, required this.image, required this.sent, required this.sending, this.onTap});
  final String label;
  final Uint8List? image;
  final bool sent, sending;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    final col = sent ? Fy.success : Fy.primary;
    return GestureDetector(
      onTap: onTap,
      child: AspectRatio(
        aspectRatio: .72,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: col.withValues(alpha: sent ? .9 : .45), width: sent ? 2 : 1.4),
            boxShadow: [BoxShadow(color: col.withValues(alpha: .15), blurRadius: 16, offset: const Offset(0, 6))],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Stack(fit: StackFit.expand, children: [
              if (image != null)
                Image.memory(image!, fit: BoxFit.cover)
              else
                Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: col.withValues(alpha: .1)),
                    child: Center(child: Ic(sent ? HugeIcons.strokeRoundedFileValidation : HugeIcons.strokeRoundedFileUpload, color: col, size: 28)),
                  ),
                  const SizedBox(height: 10),
                  Text(label, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w900)),
                ]),
              if (image != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    color: Colors.black.withValues(alpha: .55),
                    child: Text(label, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
                  ),
                ),
              if (sending) Container(color: Colors.black38, child: const Center(child: CircularProgressIndicator(color: Colors.white))),
              if (sent)
                const Positioned(
                  top: 8,
                  right: 8,
                  child: CircleAvatar(radius: 13, backgroundColor: Fy.success, child: Icon(Icons.check, size: 17, color: Colors.white)),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Step 3: waiting for the administration — orbiting dots around an hourglass.
class _WaitingRoom extends ConsumerStatefulWidget {
  const _WaitingRoom({required this.busy, required this.onRefresh});
  final bool busy;
  final Future<void> Function() onRefresh;
  @override
  ConsumerState<_WaitingRoom> createState() => _WaitingRoomState();
}

class _WaitingRoomState extends ConsumerState<_WaitingRoom> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    final s = ref.watch(sessionProvider).partner;
    return Scaffold(
      body: SafeArea(
        child: FyonaRefresh(
          onRefresh: widget.onRefresh,
          color: Fy.primary,
          child: ListView(padding: const EdgeInsets.fromLTRB(22, 22, 22, 26), children: [
            JoinSteps(active: 3, labels: joinStepLabels(ref)),
            const SizedBox(height: 26),
            Center(
              child: SizedBox(
                width: 230,
                height: 230,
                child: AnimatedBuilder(
                  animation: _c,
                  builder: (_, _) => CustomPaint(
                    painter: _OrbitPainter(t: _c.value, track: p.border),
                    child: Center(
                      child: Transform.rotate(
                        // the hourglass turns over every cycle
                        angle: Curves.easeInOutBack.transform(((_c.value * 2) % 1).clamp(0.0, 1.0) > .85 ? (((_c.value * 2) % 1) - .85) / .15 : 0) * math.pi,
                        child: Container(
                          width: 96,
                          height: 96,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Fy.primaryLight, Fy.primaryDark]),
                            boxShadow: [BoxShadow(color: Fy.primary.withValues(alpha: .45), blurRadius: 26, offset: const Offset(0, 10))],
                          ),
                          child: const Center(child: Ic(HugeIcons.strokeRoundedHourglass, size: 44, color: Colors.white)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 22),
            Text(ref.tr('pendingTitle'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            Text(ref.tr('pendingBody'), textAlign: TextAlign.center, style: TextStyle(color: p.text2, height: 1.7)),
            const SizedBox(height: 20),
            Box(
              child: Column(children: [
                _Check(ref.tr('stepAccount'), true),
                _Check(ref.tr('geoSent'), true),
                _Check(ref.tr('agreementSent'), true),
                _Check(ref.tr('stepReview'), false),
              ]),
            ),
            const SizedBox(height: 12),
            Box(
              child: Column(children: [
                KV(ref.tr('fullName'), str(s['full_name'])),
                KV(ref.tr('phone'), str(s['phone']), ltr: true),
              ]),
            ),
            if (map(ref.watch(sessionProvider).me['location']).isNotEmpty) ...[
              const SizedBox(height: 12),
              LocationSummary(
                location: map(ref.watch(sessionProvider).me['location']),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LocationScreen())),
              ),
            ],
            const SizedBox(height: 12),
            const SponsorField(),
            const SizedBox(height: 22),
            Btn(ref.tr('checkAgain'), icon: HugeIcons.strokeRoundedRefresh, busy: widget.busy, onPressed: widget.onRefresh),
            const SizedBox(height: 10),
            Btn(ref.tr('logout'), kind: BtnKind.ghost, onPressed: () => ref.read(sessionProvider.notifier).signOut()),
          ]),
        ),
      ),
    );
  }
}

class _Check extends StatelessWidget {
  const _Check(this.label, this.done);
  final String label;
  final bool done;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          done
              ? const Icon(Icons.check_circle_rounded, color: Fy.success, size: 22)
              : const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Fy.warning)),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: TextStyle(fontWeight: FontWeight.w800, color: done ? context.fy.text : Fy.warning))),
        ]),
      );
}

class _OrbitPainter extends CustomPainter {
  _OrbitPainter({required this.t, required this.track});
  final double t;
  final Color track;
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    for (final (r, speed, n, col) in [
      (size.width / 2 - 6, 1.0, 3, Fy.primary),
      (size.width / 2 - 34, -1.6, 2, Fy.warning),
    ]) {
      canvas.drawCircle(c, r, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = track);
      for (var i = 0; i < n; i++) {
        final a = 2 * math.pi * (t * speed + i / n);
        final o = c + Offset(math.cos(a), math.sin(a)) * r;
        canvas.drawCircle(o, 9, Paint()..color = col.withValues(alpha: .18));
        canvas.drawCircle(o, 5, Paint()..color = col);
      }
    }
    // a slow arc that fills and empties
    final sweep = math.pi * 2 * (.15 + .7 * (0.5 - 0.5 * math.cos(t * 2 * math.pi)));
    canvas.drawArc(Rect.fromCircle(center: c, radius: size.width / 2 - 20), -math.pi / 2 + t * 2 * math.pi, sweep, false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round
          ..color = Fy.primary.withValues(alpha: .55));
  }

  @override
  bool shouldRepaint(_OrbitPainter o) => o.t != t;
}

/// The joining steps: account · marketing areas · agreement · review.
class JoinSteps extends StatelessWidget {
  const JoinSteps({super.key, required this.active, required this.labels});
  final int active;
  final List<String> labels;
  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    return Row(children: [
      for (var i = 0; i < labels.length; i++) ...[
        Expanded(
          child: Column(children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i < active ? Fy.success : (i == active ? Fy.primary : p.surface2),
                border: Border.all(color: i <= active ? Colors.transparent : p.border),
              ),
              alignment: Alignment.center,
              child: i < active
                  ? const Icon(Icons.check, size: 17, color: Colors.white)
                  : Text('${i + 1}', style: TextStyle(fontWeight: FontWeight.w900, color: i == active ? Colors.white : p.text2)),
            ),
            const SizedBox(height: 6),
            // Owner 22-12b: «مناطق التسويق» was cut on a phone. A step's name
            // is never cut: it shrinks a little until it shows whole.
            SizedBox(
              height: 18,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(labels[i], key: Key('join-step-$i'), textAlign: TextAlign.center,
                    maxLines: 1, softWrap: false,
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: i <= active ? p.text : p.text3)),
              ),
            ),
          ]),
        ),
        if (i < labels.length - 1)
          Container(width: 10, height: 2.5, margin: const EdgeInsets.only(bottom: 20), color: i < active ? Fy.success : p.border),
      ],
    ]);
  }
}
