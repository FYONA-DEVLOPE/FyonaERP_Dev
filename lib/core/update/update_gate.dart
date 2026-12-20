import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../desktop/desktop_edition.dart';
import '../experience/experience_monitor.dart';
import '../network/api_client.dart';
import '../theme/app_colors.dart';
import 'app_update_service.dart';

/// How this install can move to [u]; null when it cannot (then nothing is
/// ever blocked, not even for a forced release).
enum UpdateRoute { play, store, windows }

typedef RouteProbe = Future<UpdateRoute?> Function(String platform, AppUpdateInfo u);

/// FYONA ERP on the App Store: used when an iOS release has no store link,
/// so the optional / forced window always appears on iPhone (owner 05-12:
/// release 1.4.138 had store_url null and nothing was shown at all).
const kIosAppStoreUrl = 'https://apps.apple.com/app/id6839845206';

Future<UpdateRoute?> probeRoute(String platform, AppUpdateInfo u) async {
  switch (platform) {
    case 'android':
      final i = await PlayInAppUpdate.info();
      if (i != null && (i.available || i.inProgress) && (u.forced ? i.immediate : (i.flexible || i.immediate))) {
        return UpdateRoute.play;
      }
      // No in-app update (e.g. installed outside Play) and no link set in
      // the panel: the app's own Play listing (owner, 02-12: a release with
      // an empty link used to show nothing at all).
      return UpdateRoute.store;
    case 'ios':
      return UpdateRoute.store; // the release link, else [kIosAppStoreUrl]
    case 'windows':
      return u.downloadPath != null && u.sha256 != null ? UpdateRoute.windows : null;
  }
  return null;
}

bool _gateRan = false;
DateTime? _lastGateRun;
bool _promptOpen = false;

/// A return to the app checks for a new release again unless it was checked
/// in the last seconds (owner 18-12: a published release took close to an
/// hour to show — it was every 30 minutes, and only on a return).
const kUpdateGateResumeEvery = Duration(seconds: 20);

/// A phone that stays open asks on a clock too, so a release published by
/// the admin (required or optional) shows within a minute.
const kUpdateGatePhoneEvery = Duration(seconds: 60);

/// The computer edition asks on a clock (it is never «resumed»).
const kUpdateGateDesktopEvery = Duration(minutes: 5);

/// Runs once per app start, after the first screen is up: queues/shows the
/// «what's new» window once per version, then offers the update. Every step
/// fails soft — an offline device or a server error changes nothing.
///
/// [resume]: the app came back to the foreground. Checked again at most every
/// [kUpdateGateResumeEvery], so people who keep the app in the background
/// still see new releases (owner 05-12).
Future<void> runUpdateGate(BuildContext context, WidgetRef ref,
    {int? buildOverride, String? platformOverride, RouteProbe probe = probeRoute,
    bool resume = false, DateTime? now}) async {
  final at = now ?? DateTime.now();
  if (resume) {
    final last = _lastGateRun;
    if (!_gateRan || _promptOpen) return;
    final every = DesktopEdition.enabled ? kUpdateGateDesktopEvery - const Duration(seconds: 20) : kUpdateGateResumeEvery;
    if (last != null && at.difference(last) < every) return;
  } else if (_gateRan && buildOverride == null) {
    return;
  }
  _gateRan = true;
  _lastGateRun = at;
  final platform = platformOverride ?? updatePlatform();
  if (platform == null) return;
  try {
    final pkg = buildOverride == null ? await PackageInfo.fromPlatform() : null;
    final build = buildOverride ?? int.tryParse(pkg!.buildNumber) ?? 0;
    if (build <= 0) return;
    final svc = ref.read(appUpdateServiceProvider);
    await svc.recordLaunch(build);
    final res = await svc.check(platform: platform, build: build);
    if (res != null && pkg != null) {
      // The server's word on the experience reports: where they go, or off.
      ExperienceMonitor.I
        ..identify(version: ExperienceMonitor.stamped(pkg.version), installId: await svc.installId())
        ..configure(res.experience);
    }
    if (res == null || !context.mounted) return; // offline / error: nothing
    if (await svc.whatsNewDue(build)) {
      final w = res.whatsNew;
      if (w != null && w.build == build && !w.isEmpty && context.mounted) {
        await showWhatsNew(context, w);
      }
      await svc.markWhatsNewShown(); // answered by the server: never again
    }
    final u = res.update;
    if (u == null) {
      ref.read(pendingOptionalUpdateProvider.notifier).state = null;
      return;
    }
    if (!context.mounted) return;
    final route = await probe(platform, u);
    // An optional update the user has not installed stays reachable from the
    // end of the profile («التحديثات») until it is installed (owner 16-12).
    ref.read(pendingOptionalUpdateProvider.notifier).state =
        route == null || u.forced ? null : PendingUpdate(u, route);
    if (route == null || !context.mounted || _promptOpen || await svc.snoozed(u)) return;
    if (!context.mounted) return;
    _promptOpen = true;
    try {
      await showUpdatePrompt(context, ref, u, route);
      // Closed in any way (outside tap, back, «later», the store button): an
      // optional offer waits until tomorrow — the clock asks every minute
      // now, and it stays reachable from «التحديثات» in the profile.
      if (!u.forced) await svc.snooze(u);
    } finally {
      _promptOpen = false;
    }
  } catch (_) {
    // Never let the update check disturb the app.
  }
}

/// An optional update that waits for the user, with the way to install it.
class PendingUpdate {
  const PendingUpdate(this.info, this.route);
  final AppUpdateInfo info;
  final UpdateRoute route;
}

/// Null when there is nothing to install, when the update is required (its
/// own window cannot be left), or once the newer copy is running.
final pendingOptionalUpdateProvider = StateProvider<PendingUpdate?>((_) => null);

/// «التحديثات» at the end of the profile: shown only while an optional
/// update waits. It opens the same burgundy window with the details.
class PendingUpdateButton extends ConsumerWidget {
  const PendingUpdateButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(pendingOptionalUpdateProvider);
    if (pending == null) return const SizedBox.shrink();
    final ar = _ar(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        key: const Key('profile-updates'),
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [Color(0xFFC01838), AppColors.primary, Color(0xFF7A1020)],
            ),
            borderRadius: BorderRadius.circular(16),
            boxShadow: [BoxShadow(color: AppColors.primary.withAlpha(70), blurRadius: 14, offset: const Offset(0, 6))],
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () async {
              if (_promptOpen) return;
              _promptOpen = true;
              try {
                await showUpdatePrompt(context, ref, pending.info, pending.route);
              } finally {
                _promptOpen = false;
              }
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
              child: Row(children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(color: Colors.white.withAlpha(34), borderRadius: BorderRadius.circular(12)),
                  alignment: Alignment.center,
                  child: const Icon(Icons.download_for_offline_rounded, color: Colors.white, size: 21),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(ar ? 'التحديثات' : 'Updates',
                        style: const TextStyle(fontFamily: 'Cairo', color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
                    Text(ar ? 'إصدار جديد ${pending.info.version} — اضغط لرؤية التفاصيل والتحديث' : 'New version ${pending.info.version} — tap for details and update',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontFamily: 'Cairo', color: Colors.white.withAlpha(225), fontSize: 11.5)),
                  ]),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(9)),
                  child: Text(ar ? 'جديد' : 'New',
                      style: const TextStyle(fontFamily: 'Cairo', color: AppColors.primaryDark, fontWeight: FontWeight.w800, fontSize: 11)),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

@visibleForTesting
void resetUpdateGateForTest() {
  _gateRan = false;
  _lastGateRun = null;
  _promptOpen = false;
}

bool _ar(BuildContext c) => Localizations.localeOf(c).languageCode == 'ar';

// ── «ما الجديد» ─────────────────────────────────────────────────────────────

Future<void> showWhatsNew(BuildContext context, WhatsNewInfo w) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'whats-new',
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 420),
    pageBuilder: (_, _, _) => _WhatsNew(info: w),
    transitionBuilder: (_, a, _, child) {
      final c = CurvedAnimation(parent: a, curve: Curves.easeOutBack, reverseCurve: Curves.easeIn);
      return FadeTransition(
        opacity: a,
        child: ScaleTransition(scale: Tween(begin: .86, end: 1.0).animate(c), child: child),
      );
    },
  );
}

class _WhatsNew extends StatefulWidget {
  const _WhatsNew({required this.info});
  final WhatsNewInfo info;
  @override
  State<_WhatsNew> createState() => _WhatsNewState();
}

class _WhatsNewState extends State<_WhatsNew> with TickerProviderStateMixin {
  late final AnimationController _wave =
      AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();
  late final AnimationController _list =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..forward();

  @override
  void dispose() {
    _wave.dispose();
    _list.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ar = _ar(context);
    final notes = widget.info.notes(ar);
    return Center(
      child: Material(
        key: const Key('whats-new'),
        color: Colors.transparent,
        child: Container(
          width: math.min(MediaQuery.sizeOf(context).width - 40, 420),
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .8),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [BoxShadow(color: AppColors.primary.withValues(alpha: .35), blurRadius: 40, offset: const Offset(0, 16))],
          ),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _BurgundyHeader(
              wave: _wave,
              title: ar ? 'ما الجديد' : "What's new",
              subtitle: ar ? 'الإصدار ${widget.info.version}' : 'Version ${widget.info.version}',
              icon: Icons.rocket_launch_rounded,
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
                itemCount: notes.length,
                itemBuilder: (_, i) {
                  final start = (i * .12).clamp(0.0, .7);
                  final anim = CurvedAnimation(parent: _list, curve: Interval(start, math.min(start + .45, 1), curve: Curves.easeOutCubic));
                  return FadeTransition(
                    opacity: anim,
                    child: SlideTransition(
                      position: Tween(begin: Offset(ar ? -.15 : .15, 0), end: Offset.zero).animate(anim),
                      child: _Bullet(text: notes[i]),
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              child: FilledButton(
                key: const Key('whats-new-ok'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () => Navigator.of(context).pop(),
                child: Text(ar ? 'تمام' : 'Got it', style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            margin: const EdgeInsets.only(top: 6),
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(colors: [AppColors.primaryLight, AppColors.primaryDark]),
              boxShadow: [BoxShadow(color: AppColors.primary.withValues(alpha: .5), blurRadius: 6)],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: TextStyle(color: AppColors.textPrimary, fontSize: 15, height: 1.45))),
        ]),
      );
}

/// Burgundy header with slow moving light waves.
class _BurgundyHeader extends StatelessWidget {
  const _BurgundyHeader({required this.wave, required this.title, required this.subtitle, required this.icon});
  final Animation<double> wave;
  final String title, subtitle;
  final IconData icon;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 150,
        child: AnimatedBuilder(
          animation: wave,
          builder: (_, _) => CustomPaint(
            painter: _WavePainter(wave.value),
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Transform.translate(
                  offset: Offset(0, math.sin(wave.value * 2 * math.pi * 2) * 4),
                  child: Container(
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: .16),
                      border: Border.all(color: Colors.white.withValues(alpha: .35)),
                    ),
                    child: Icon(icon, color: Colors.white, size: 30),
                  ),
                ),
                const SizedBox(height: 10),
                Text(title, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(subtitle, style: TextStyle(color: Colors.white.withValues(alpha: .8), fontSize: 13)),
              ]),
            ),
          ),
        ),
      );
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size s) {
    final rect = Offset.zero & s;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [AppColors.primaryLight, AppColors.primary, AppColors.primaryDark],
        ).createShader(rect),
    );
    for (var k = 0; k < 3; k++) {
      final path = Path()..moveTo(0, s.height);
      final amp = 10.0 + k * 6, base = s.height * (.55 + k * .14);
      for (double x = 0; x <= s.width; x += 6) {
        path.lineTo(x, base + math.sin((x / s.width * 2 * math.pi) + (t * 2 * math.pi) + k * 1.7) * amp);
      }
      path
        ..lineTo(s.width, s.height)
        ..close();
      canvas.drawPath(path, Paint()..color = Colors.white.withValues(alpha: .06 + k * .03));
    }
  }

  @override
  bool shouldRepaint(_WavePainter o) => o.t != t;
}

// ── The update offer ────────────────────────────────────────────────────────

Future<void> showUpdatePrompt(BuildContext context, WidgetRef ref, AppUpdateInfo u, UpdateRoute route) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: !u.forced,
    barrierLabel: 'update',
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 380),
    pageBuilder: (_, _, _) => PopScope(canPop: !u.forced, child: _UpdatePrompt(info: u, route: route)),
    transitionBuilder: (_, a, _, child) => FadeTransition(
      opacity: a,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, .08), end: Offset.zero)
            .animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
        child: child,
      ),
    ),
  );
}

class _UpdatePrompt extends ConsumerStatefulWidget {
  const _UpdatePrompt({required this.info, required this.route});
  final AppUpdateInfo info;
  final UpdateRoute route;
  @override
  ConsumerState<_UpdatePrompt> createState() => _UpdatePromptState();
}

class _UpdatePromptState extends ConsumerState<_UpdatePrompt> with TickerProviderStateMixin {
  late final AnimationController _wave =
      AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();
  double? _progress;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  AppUpdateInfo get u => widget.info;

  Future<void> _update() async {
    final ar = _ar(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      switch (widget.route) {
        case UpdateRoute.play:
          final ok = await PlayInAppUpdate.start(immediate: u.forced);
          if (!u.forced && ok && mounted) Navigator.of(context).pop();
          if (!ok && u.storeUrl != null) await _openStore();
        case UpdateRoute.store:
          await _openStore();
          if (!u.forced && mounted) Navigator.of(context).pop();
        case UpdateRoute.windows:
          final dir = await getTemporaryDirectory();
          final file = await downloadWindowsPackage(ref.read(dioProvider), u, dir,
              onProgress: (p) => mounted ? setState(() => _progress = p) : null);
          if (file == null) {
            _error = ar ? 'تعذر التحقق من ملف التحديث، حاول لاحقاً' : 'The update file could not be verified. Try later.';
          } else if (await launchWindowsPackage(file)) {
            // Data stays in the user's folder; the installer only replaces the program.
            exit(0);
          } else {
            _error = ar ? 'توقيع ملف التحديث غير سليم — لم يُشغَّل' : 'The update signature is not valid — not started.';
          }
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
        });
      }
    }
  }

  Future<void> _openStore() async {
    var url = u.storeUrl;
    if (url == null && Platform.isAndroid) {
      final pkg = (await PackageInfo.fromPlatform()).packageName;
      if (pkg.isNotEmpty) url = 'https://play.google.com/store/apps/details?id=$pkg';
    }
    if (url == null && Platform.isIOS) url = kIosAppStoreUrl;
    if (url == null) return;
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final ar = _ar(context);
    final notes = u.notes(ar);
    return Center(
      child: Material(
        key: Key(u.forced ? 'update-forced' : 'update-optional'),
        color: Colors.transparent,
        child: Container(
          width: math.min(MediaQuery.sizeOf(context).width - 40, widget.route == UpdateRoute.windows ? 520 : 420),
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .82),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [BoxShadow(color: AppColors.primary.withValues(alpha: .3), blurRadius: 36, offset: const Offset(0, 14))],
          ),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _BurgundyHeader(
              wave: _wave,
              title: u.forced ? (ar ? 'تحديث مطلوب' : 'Update required') : (ar ? 'تحديث جديد متاح' : 'New update available'),
              subtitle: ar ? 'الإصدار ${u.version}' : 'Version ${u.version}',
              icon: u.forced ? Icons.system_update_rounded : Icons.download_for_offline_rounded,
            ),
            Flexible(
              child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 16, 20, 4), children: [
                if (u.forced)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      ar
                          ? 'هذا الإصدار ضروري لاستمرار الخدمة. بياناتك المحفوظة على جهازك تبقى كما هي.'
                          : 'This version is required to continue. Your data on this device stays as it is.',
                      style: TextStyle(color: AppColors.textSecondary, height: 1.4),
                    ),
                  ),
                for (final n in notes) _Bullet(text: n),
                if (_progress != null) ...[
                  const SizedBox(height: 6),
                  LinearProgressIndicator(value: _progress, color: AppColors.primary, minHeight: 6, borderRadius: BorderRadius.circular(4)),
                  const SizedBox(height: 8),
                  // The computer: what happens next, so a closing window is
                  // expected and not a surprise.
                  if (widget.route == UpdateRoute.windows)
                    Text(
                      ar
                          ? 'جارٍ تنزيل التحديث ${((_progress ?? 0) * 100).round()}٪ — بعد اكتماله يُثبَّت ويُعاد فتح FYONA تلقائياً.'
                          : 'Downloading ${((_progress ?? 0) * 100).round()}% — FYONA will install it and open again by itself.',
                      key: const Key('update-progress-text'),
                      style: TextStyle(color: AppColors.textSecondary, fontSize: 13, height: 1.4),
                    ),
                  const SizedBox(height: 6),
                ],
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(_error!, style: const TextStyle(color: Colors.redAccent)),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
              child: Row(children: [
                if (!u.forced) ...[
                  Expanded(
                    child: OutlinedButton(
                      key: const Key('update-later'),
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                      onPressed: _busy
                          ? null
                          : () {
                              unawaited(ref.read(appUpdateServiceProvider).snooze(u));
                              Navigator.of(context).pop();
                            },
                      child: Text(ar ? 'لاحقاً' : 'Later'),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: FilledButton(
                    key: const Key('update-now'),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: _busy ? null : _update,
                    child: _busy
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : Text(ar ? 'تحديث الآن' : 'Update now', style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Flexible Play update finished downloading in the background: offer the
/// restart (the app's data is untouched by the install).
void listenPlayDownloads(GlobalKey<ScaffoldMessengerState>? messenger, BuildContext context) {
  if (!Platform.isAndroid) return;
  PlayInAppUpdate.channel.setMethodCallHandler((call) async {
    if (call.method != 'downloaded') return;
    final ar = context.mounted && _ar(context);
    final m = messenger?.currentState ?? (context.mounted ? ScaffoldMessenger.maybeOf(context) : null);
    m?.showSnackBar(SnackBar(
      duration: const Duration(days: 1),
      content: Text(ar ? 'تم تنزيل التحديث' : 'Update downloaded'),
      action: SnackBarAction(label: ar ? 'إعادة التشغيل' : 'Restart', onPressed: PlayInAppUpdate.complete),
    ));
  });
}
