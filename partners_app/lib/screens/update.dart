import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/api.dart';
import '../core/apk_installer.dart';
import '../core/config.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../widgets/logo.dart';
import '../widgets/ui.dart';

/// Owner 17-12: the administration publishes a new marketers' build from the
/// admin app's «مركز التحديثات» (apk + one change per line). Every older copy
/// stops on this page: the file is downloaded and checked here, installed
/// by Android's installer from inside the app (no browser, no link), and the
/// app reopens on the new version.
class AppUpdate {
  const AppUpdate({required this.id, required this.version, required this.build, required this.notesAr, required this.notesEn,
      required this.path, this.sha256, this.size});
  final String id, version, path;
  final int build;
  final List<String> notesAr, notesEn;
  final String? sha256;
  final int? size;

  static AppUpdate? fromJson(dynamic v) {
    final m = map(v);
    final build = num0(m['build']).toInt();
    if (str(m['id']).isEmpty || build <= AppConfig.build || str(m['download_path']).isEmpty) return null;
    List<String> lines(dynamic x) => x is List ? [for (final e in x) if ('$e'.trim().isNotEmpty) '$e'.trim()] : const [];
    return AppUpdate(
      id: str(m['id']),
      version: str(m['version']),
      build: build,
      notesAr: lines(m['notes_ar']),
      notesEn: lines(m['notes_en']),
      path: str(m['download_path']),
      sha256: m['sha256'] == null ? null : str(m['sha256']),
      size: m['size'] == null ? null : num0(m['size']).toInt(),
    );
  }
}

final appUpdateProvider = StateProvider<AppUpdate?>((_) => null);

/// Asks the server at start, every 30 minutes and whenever the app comes
/// back to the front. A failed question changes nothing.
class UpdateWatch extends ConsumerStatefulWidget {
  const UpdateWatch({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<UpdateWatch> createState() => _UpdateWatchState();
}

class _UpdateWatchState extends ConsumerState<UpdateWatch> with WidgetsBindingObserver {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    if (!Platform.isAndroid || AppConfig.build <= 0) return;
    WidgetsBinding.instance.addObserver(this);
    _t = Timer.periodic(const Duration(minutes: 30), (_) => _ask());
    Future.delayed(const Duration(seconds: 2), _ask);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _ask();
  }

  Future<void> _ask() async {
    try {
      final d = map(await ref.read(apiProvider).get('/app/update', query: {'platform': 'partners_android', 'build': AppConfig.build}));
      final u = AppUpdate.fromJson(d['update']);
      if (!mounted) return;
      final cur = ref.read(appUpdateProvider);
      if (u?.id != cur?.id) ref.read(appUpdateProvider.notifier).state = u;
    } catch (_) {}
  }

  @override
  void dispose() {
    _t?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class UpdateScreen extends ConsumerStatefulWidget {
  const UpdateScreen({super.key, required this.update});
  final AppUpdate update;
  @override
  ConsumerState<UpdateScreen> createState() => _UpdateScreenState();
}

class _UpdateScreenState extends ConsumerState<UpdateScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _glow = AnimationController(vsync: this, duration: const Duration(seconds: 3))..repeat(reverse: true);
  double? _progress;
  String? _error, _hint;
  bool _busy = false;
  StreamSubscription<Map<String, String>>? _sub;

  AppUpdate get u => widget.update;
  String _t(String k) => trIn(ref.read(localeProvider), k);

  @override
  void dispose() {
    _glow.dispose();
    _sub?.cancel();
    super.dispose();
  }

  Future<bool> _verified(File f) async {
    try {
      if (!await f.exists()) return false;
      if (u.size != null && await f.length() != u.size) return false;
      if (u.sha256 == null) return false;
      return (await sha256.bind(f.openRead()).first).toString() == u.sha256;
    } catch (_) {
      return false;
    }
  }

  Future<void> _go() async {
    HapticFeedback.mediumImpact();
    setState(() {
      _busy = true;
      _error = null;
      _hint = null;
      _progress = 0;
    });
    final err = await _install();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _progress = null;
      _error = err;
    });
  }

  Future<String?> _install() async {
    final file = File('${Directory.systemTemp.path}/FYONA_Partners-${u.build}.apk');
    try {
      if (!await _verified(file)) {
        if (await file.exists()) await file.delete();
        await ref.read(apiProvider).download(u.path, file.path, onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        });
        if (!await _verified(file)) {
          try {
            await file.delete();
          } catch (_) {}
          return _t('updVerify');
        }
      }
    } catch (_) {
      return _t('updNet');
    }
    final tr = _t;
    if (!await ApkInstaller.canInstall()) {
      await ApkInstaller.openSettings();
      if (mounted) setState(() => _hint = tr('updAllow'));
      return null;
    }
    _sub ??= ApkInstaller.status.listen((s) {
      if (!mounted) return;
      setState(() {
        switch (s['status']) {
          case 'confirm':
            _hint = tr('updConfirm');
          case 'cancelled':
            _hint = null;
            _error = tr('updCancelled');
          case 'failed':
            _hint = null;
            _error = tr('updFailed');
        }
      });
    });
    final err = await ApkInstaller.install(file.path);
    if (err != null) return '${tr('updFailed')} ($err)';
    if (mounted) setState(() => _hint = tr('updInstalling'));
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final en = ref.watch(localeProvider) == 'en';
    final notes = (en && u.notesEn.isNotEmpty) ? u.notesEn : u.notesAr;
    final pct = ((_progress ?? 0) * 100).round();
    return PopScope(
      canPop: false,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: Fy.primaryDark,
          body: Stack(children: [
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Fy.primaryLight, Fy.primary, Fy.primaryDark, Color(0xFF4A0A15)],
                    stops: [0, .3, .72, 1],
                  ),
                ),
              ),
            ),
            // soft circles of light
            Positioned(top: -90, right: -70, child: _orb(260, .10)),
            Positioned(bottom: 120, left: -90, child: _orb(220, .07)),
            SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
                    child: Column(children: [
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: .14),
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(color: Colors.white.withValues(alpha: .25)),
                          ),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const Ic(HugeIcons.strokeRoundedSquareLock02, size: 14, color: Colors.white),
                            const SizedBox(width: 5),
                            Text(ref.tr('updRequired'), style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800)),
                          ]),
                        ),
                      ),
                      const SizedBox(height: 8),
                      AnimatedBuilder(
                        animation: _glow,
                        builder: (_, c) => Container(
                          width: 104,
                          height: 104,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(30),
                            boxShadow: [
                              BoxShadow(color: Colors.white.withValues(alpha: .18 + .22 * _glow.value), blurRadius: 24 + 18 * _glow.value),
                            ],
                          ),
                          child: c,
                        ),
                        child: const PartnersLogo(size: 80, dark: false),
                      ),
                      const SizedBox(height: 18),
                      Text(ref.tr('updTitle'), style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 4),
                      Text(ref.tr('updSub'), textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white.withValues(alpha: .82), fontSize: 14, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .18), borderRadius: BorderRadius.circular(99)),
                        child: Text(ref.tr('updVersion', {'v': u.version}), textDirection: TextDirection.ltr,
                            style: const TextStyle(color: Color(0xFFF6D27A), fontWeight: FontWeight.w900, fontSize: 13)),
                      ),
                      const SizedBox(height: 18),
                      Flexible(
                        child: Container(
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: .10),
                            borderRadius: BorderRadius.circular(22),
                            border: Border.all(color: Colors.white.withValues(alpha: .2)),
                          ),
                          child: ListView(
                            shrinkWrap: true,
                            padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
                            children: [
                              Row(children: [
                                const Ic(HugeIcons.strokeRoundedRocket01, size: 18, color: Color(0xFFF6D27A)),
                                const SizedBox(width: 6),
                                Text(ref.tr('updWhatsNew'), style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w900)),
                              ]),
                              const SizedBox(height: 12),
                              for (final (i, n) in (notes.isEmpty ? [ref.tr('updDefault')] : notes).indexed)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 12),
                                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Container(
                                      width: 24,
                                      height: 24,
                                      decoration: BoxDecoration(color: const Color(0xFFF6D27A), borderRadius: BorderRadius.circular(8)),
                                      child: Center(
                                        child: Text('${i + 1}', style: const TextStyle(color: Fy.primaryDark, fontWeight: FontWeight.w900, fontSize: 12)),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(n, style: const TextStyle(color: Colors.white, fontSize: 14.5, height: 1.6, fontWeight: FontWeight.w600)),
                                    ),
                                  ]),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (_progress != null) ...[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: LinearProgressIndicator(
                            value: _progress == 0 ? null : _progress,
                            minHeight: 9,
                            color: const Color(0xFFF6D27A),
                            backgroundColor: Colors.white.withValues(alpha: .2),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(ref.tr('updDownloading', {'p': '$pct'}), textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white.withValues(alpha: .88), fontSize: 12.5, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 10),
                      ],
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Text(_error!, textAlign: TextAlign.center,
                              style: const TextStyle(color: Color(0xFFF6D27A), fontWeight: FontWeight.w800, height: 1.5)),
                        ),
                      if (_hint != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Text(_hint!, textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, height: 1.6)),
                        ),
                      SizedBox(
                        width: double.infinity,
                        height: 54,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: Fy.primaryDark,
                            disabledBackgroundColor: Colors.white.withValues(alpha: .55),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
                          ),
                          onPressed: _busy ? null : _go,
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const Ic(HugeIcons.strokeRoundedDownload04, size: 20, color: Fy.primaryDark),
                            const SizedBox(width: 8),
                            Text(_busy ? ref.tr('updBusy') : ref.tr('updNow'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                          ]),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(ref.tr('updKeep'), style: TextStyle(color: Colors.white.withValues(alpha: .72), fontSize: 12)),
                    ]),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _orb(double size, double a) => IgnorePointer(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(colors: [Colors.white.withValues(alpha: a), Colors.transparent]),
          ),
        ),
      );
}
