import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import '../core/config.dart';
import '../core/format.dart';
import '../core/theme.dart';

/// The tutorials' player (owner 22-12c). The film is on YouTube and plays
/// inside the app through one small page of our server; nothing is stored on
/// the phone. Our own controls sit on top: play, the parts of the video,
/// speed, quality, full screen — and, while the video is still loading,
/// something to play with instead of a frozen picture.

/// What plays the video. The real one is a web view; tests use a fake.
abstract class TutorialEngine {
  Stream<Map<String, dynamic>> get events;
  Widget view();
  void send(String command, [Object? arg]);
  void dispose();
}

class WebTutorialEngine implements TutorialEngine {
  WebTutorialEngine(String youtubeId, {int start = 0, String lang = 'ar'}) {
    final url = '${AppConfig.api}/tutorials/player?v=$youtubeId&s=$start&hl=$lang&pv=3';
    final PlatformWebViewControllerCreationParams params = WebViewPlatform.instance is WebKitWebViewPlatform
        ? WebKitWebViewControllerCreationParams(allowsInlineMediaPlayback: true, mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{})
        : const PlatformWebViewControllerCreationParams();
    _c = WebViewController.fromPlatformCreationParams(params)
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..addJavaScriptChannel('Fyona', onMessageReceived: (m) {
        try {
          final d = jsonDecode(m.message);
          if (d is Map) _events.add(map(d));
        } catch (_) {}
      })
      ..setNavigationDelegate(NavigationDelegate(
        // The page stays what it is: a tap inside the video never leaves it.
        onNavigationRequest: (r) {
          final host = Uri.tryParse(r.url)?.host ?? '';
          final ours = host == Uri.parse(AppConfig.api).host;
          final yt = host.endsWith('youtube.com') || host.endsWith('youtube-nocookie.com') || host.endsWith('google.com') || host.endsWith('gstatic.com') || host.endsWith('doubleclick.net');
          return ours || yt || r.url == 'about:blank' ? NavigationDecision.navigate : NavigationDecision.prevent;
        },
        onWebResourceError: (e) {
          if (e.isForMainFrame ?? false) _events.add({'t': 'error', 'code': -1});
        },
      ));
    final platform = _c.platform;
    if (platform is AndroidWebViewController) platform.setMediaPlaybackRequiresUserGesture(false);
    _c.loadRequest(Uri.parse(url));
  }

  late final WebViewController _c;
  final _events = StreamController<Map<String, dynamic>>.broadcast();

  @override
  Stream<Map<String, dynamic>> get events => _events.stream;
  @override
  Widget view() => WebViewWidget(controller: _c);
  @override
  void send(String command, [Object? arg]) => _c.runJavaScript('cmd(${jsonEncode(command)},${jsonEncode(arg)})');
  @override
  void dispose() {
    _c.loadRequest(Uri.parse('about:blank'));
    _events.close();
  }
}

String clock(num seconds) {
  final s = seconds.isFinite ? seconds.floor() : 0;
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, x = s % 60;
  return '${h > 0 ? '$h:' : ''}${h > 0 ? m.toString().padLeft(2, '0') : '$m'}:${x.toString().padLeft(2, '0')}';
}

const kQualityNames = {'tiny': '144p', 'small': '240p', 'medium': '360p', 'large': '480p', 'hd720': '720p', 'hd1080': '1080p', 'hd1440': '1440p', 'hd2160': '4K', 'highres': '4K+'};
const kSpeeds = [1.0, 1.25, 1.5, 2.0];

/// The index of the part playing at [pos] (the last one that has started).
int partAt(List<Map<String, dynamic>> parts, double pos) {
  var cur = -1;
  for (var i = 0; i < parts.length; i++) {
    if (num0(parts[i]['t']) <= pos + .5) cur = i;
  }
  return cur;
}

typedef EngineFactory = TutorialEngine Function(String youtubeId, String lang);

class TutorialPlayerScreen extends StatefulWidget {
  const TutorialPlayerScreen({super.key, required this.video, required this.lang, this.engine, this.more = const []});
  final Map<String, dynamic> video;
  final String lang;
  final EngineFactory? engine;

  /// The other videos of the same section, offered under this one.
  final List<Map<String, dynamic>> more;

  @override
  State<TutorialPlayerScreen> createState() => _TutorialPlayerScreenState();
}

class _TutorialPlayerScreenState extends State<TutorialPlayerScreen> {
  late Map<String, dynamic> _video = widget.video;
  late TutorialEngine _engine;
  StreamSubscription<Map<String, dynamic>>? _sub;
  Timer? _hide;
  bool _ready = false, _started = false, _playing = false, _waiting = true, _ended = false, _full = false, _controls = true, _muted = false;
  double _pos = 0, _dur = 0, _buf = 0, _rate = 1;
  double? _drag;
  String _quality = '', _wantQuality = 'auto';
  List<String> _levels = const [];
  int? _error;

  bool get _ar => widget.lang != 'en';
  String _t(String ar, String en) => _ar ? ar : en;
  List<Map<String, dynamic>> get _parts => [if (_video['chapters'] is List) for (final c in _video['chapters'] as List) if (c is Map) map(c)];

  @override
  void initState() {
    super.initState();
    _open();
  }

  void _open() {
    _engine = (widget.engine ?? (id, lang) => WebTutorialEngine(id, lang: lang))(str(_video['youtube_id']), widget.lang);
    _sub = _engine.events.listen(_on);
  }

  void _on(Map<String, dynamic> e) {
    if (!mounted) return;
    setState(() {
      switch (str(e['t'])) {
        case 'ready':
          _ready = true;
          _dur = num0(e['dur']);
        case 'state':
          final s = num0(e['s']).toInt();
          _playing = s == 1;
          _waiting = s == 3 || s == -1 || s == 5;
          _ended = s == 0;
          if (s == 1) {
            _started = true;
            _error = null;
            _autoHide();
          }
          if (e['levels'] is List) _levels = [for (final x in e['levels'] as List) if (kQualityNames.containsKey(x)) str(x)];
        case 'time':
          _pos = num0(e['pos']);
          if (num0(e['dur']) > 0) _dur = num0(e['dur']);
          _buf = num0(e['buf']);
          _rate = num0(e['rate']) == 0 ? 1 : num0(e['rate']);
          _quality = str(e['q']);
        case 'quality':
          _quality = str(e['q']);
        case 'muted':
          // The device refused to start with sound: it plays silent until he asks.
          _muted = true;
        case 'error':
          _error = num0(e['code']).toInt();
          _waiting = false;
      }
    });
  }

  void _autoHide() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 3), () {
      if (mounted && _playing && _drag == null) setState(() => _controls = false);
    });
  }

  void _toggleControls() {
    setState(() => _controls = !_controls);
    if (_controls) _autoHide();
  }

  void _playPause() {
    if (_ended) {
      _seek(0);
      _engine.send('play');
    } else {
      _engine.send(_playing ? 'pause' : 'play');
    }
    setState(() => _controls = true);
    _autoHide();
  }

  void _seek(double to) {
    final t = to.clamp(0, _dur > 0 ? _dur : to).toDouble();
    _engine.send('seek', t);
    _engine.send('play');
    setState(() {
      _pos = t;
      _waiting = true;
      _ended = false;
    });
  }

  void _speed(double r) {
    _engine.send('rate', r);
    setState(() => _rate = r);
  }

  void _setQuality(String q) {
    _engine.send('quality', q == 'auto' ? 'default' : q);
    setState(() => _wantQuality = q);
  }

  Future<void> _fullScreen(bool on) async {
    setState(() => _full = on);
    if (on) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      await SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    } else {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    }
  }

  void _switchTo(Map<String, dynamic> v) {
    _sub?.cancel();
    _engine.dispose();
    setState(() {
      _video = v;
      _ready = _started = _playing = _ended = _muted = false;
      _waiting = true;
      _pos = _dur = _buf = 0;
      _rate = 1;
      _error = null;
      _levels = const [];
      _quality = '';
      _wantQuality = 'auto';
      _controls = true;
    });
    _open();
  }

  @override
  void dispose() {
    _hide?.cancel();
    _sub?.cancel();
    _engine.dispose();
    if (_full) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    }
    super.dispose();
  }

  // ── menus ──

  Future<void> _menu(String title, List<(String, String, bool)> items, void Function(String) pick) async {
    final p = context.fy;
    final v = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: p.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(padding: const EdgeInsets.fromLTRB(18, 16, 18, 8), child: Text(title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
            for (final it in items)
              ListTile(
                key: ValueKey('menu-${it.$1}'),
                dense: true,
                title: Text(it.$2, style: TextStyle(fontWeight: FontWeight.w800, color: it.$3 ? Fy.primaryLight : p.text)),
                trailing: it.$3 ? const Icon(Icons.check_rounded, color: Fy.primaryLight) : null,
                onTap: () => Navigator.pop(c, it.$1),
              ),
            const SizedBox(height: 8),
          ]),
        ),
      ),
    );
    if (v != null) pick(v);
  }

  void _speedMenu() => _menu(_t('سرعة الشرح', 'Speed'), [for (final r in kSpeeds) ('$r', r == 1 ? _t('عادية', 'Normal') : '$r×', (_rate - r).abs() < .01)], (v) => _speed(double.parse(v)));

  void _qualityMenu() => _menu(
      _t('جودة الفيديو', 'Quality'),
      [
        ('auto', _t('تلقائية حسب الإنترنت', 'Auto (by connection)'), _wantQuality == 'auto'),
        for (final q in _levels) (q, kQualityNames[q]!, _wantQuality == q),
      ],
      _setQuality);

  // ── build ──

  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    final player = _player(context);
    if (_full) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (did, _) {
          if (!did) _fullScreen(false);
        },
        child: Scaffold(backgroundColor: Colors.black, body: Center(child: player)),
      );
    }
    final parts = _parts;
    final cur = partAt(parts, _pos);
    final title = str(_video[_ar ? 'title_ar' : 'title_en'], str(_video['title_ar']));
    final about = str(_video[_ar ? 'about_ar' : 'about_en']);
    final others = [for (final v in widget.more) if (str(v['id']) != str(_video['id'])) v];
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: Column(children: [
          // The video stays at the top; everything under it scrolls.
          player,
          Expanded(
            child: SingleChildScrollView(
             padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
             child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18, height: 1.45))),
                IconButton(
                  key: const ValueKey('player-close'),
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: Icon(Icons.close_rounded, color: p.text2),
                ),
              ]),
              if (about.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(about, style: TextStyle(color: p.text2, height: 1.7))),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                _Pill(key: const ValueKey('open-speed'), icon: Icons.speed_rounded, label: _rate == 1 ? _t('السرعة', 'Speed') : '${_rate == _rate.roundToDouble() ? _rate.toInt() : _rate}×', on: _rate != 1, onTap: _speedMenu),
                _Pill(
                    key: const ValueKey('open-quality'),
                    icon: Icons.hd_rounded,
                    label: _wantQuality == 'auto' ? '${_t('الجودة: تلقائية', 'Quality: auto')}${kQualityNames[_quality] == null ? '' : ' · ${kQualityNames[_quality]}'}' : '${_t('الجودة', 'Quality')}: ${kQualityNames[_wantQuality]}',
                    on: _wantQuality != 'auto',
                    onTap: _qualityMenu),
                _Pill(key: const ValueKey('open-full'), icon: Icons.fullscreen_rounded, label: _t('تكبير الشاشة', 'Full screen'), onTap: () => _fullScreen(true)),
              ]),
              if (parts.isNotEmpty) ...[
                const SizedBox(height: 18),
                Text(_t('أجزاء الشرح', 'Parts'), style: TextStyle(fontWeight: FontWeight.w900, color: p.text2, fontSize: 13)),
                const SizedBox(height: 8),
                for (var i = 0; i < parts.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Material(
                      color: i == cur ? Fy.primary.withValues(alpha: p.dark ? .22 : .10) : p.surface,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        key: ValueKey('part-$i'),
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => _seek(num0(parts[i]['t'])),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: i == cur ? Fy.primary : p.border)),
                          child: Row(children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(color: i == cur ? Fy.primary : p.surface2, borderRadius: BorderRadius.circular(8)),
                              child: Text(clock(num0(parts[i]['t'])), textDirection: TextDirection.ltr, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12, color: i == cur ? Colors.white : p.text2)),
                            ),
                            const SizedBox(width: 10),
                            Expanded(child: Text(str(parts[i][_ar ? 'title_ar' : 'title_en'], str(parts[i]['title_ar'])), style: const TextStyle(fontWeight: FontWeight.w800, height: 1.4))),
                            if (i == cur) const Icon(Icons.graphic_eq_rounded, color: Fy.primaryLight, size: 18),
                          ]),
                        ),
                      ),
                    ),
                  ),
              ],
              if (others.isNotEmpty) ...[
                const SizedBox(height: 18),
                Text(_t('في نفس القسم', 'In this section'), style: TextStyle(fontWeight: FontWeight.w900, color: p.text2, fontSize: 13)),
                const SizedBox(height: 8),
                for (final v in others) Padding(padding: const EdgeInsets.only(bottom: 8), child: TutorialTile(video: v, lang: widget.lang, compact: true, onTap: () => _switchTo(v))),
              ],
             ]),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _player(BuildContext context) {
    final parts = _parts;
    final shown = _controls || !_playing;
    final pos = _drag ?? _pos;
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: ColoredBox(
        color: Colors.black,
        child: Stack(fit: StackFit.expand, children: [
          _engine.view(),
          // Until the first frame plays, the video's own picture — at once.
          if (!_started && _error == null) Image.network(str(_video['thumb']), fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink()),
          // Our own layer takes every tap: YouTube's page is never touched.
          Positioned.fill(child: GestureDetector(key: const ValueKey('player-tap'), behavior: HitTestBehavior.opaque, onTap: _toggleControls, onDoubleTap: _playPause)),
          if (_error != null)
            _ErrorCard(ar: _ar, code: _error!, youtubeId: str(_video['youtube_id']), onRetry: () => _switchTo(_video))
          else if (_waiting || !_ready)
            WaitPlay(ar: _ar, first: !_started),
          if (_muted && _error == null)
            PositionedDirectional(
              top: 8,
              start: 8,
              child: Material(
                color: Fy.primary,
                borderRadius: BorderRadius.circular(20),
                child: InkWell(
                  key: const ValueKey('player-unmute'),
                  borderRadius: BorderRadius.circular(20),
                  onTap: () {
                    _engine.send('unmute');
                    setState(() => _muted = false);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.volume_off_rounded, color: Colors.white, size: 18),
                      const SizedBox(width: 6),
                      Text(_t('اضغط لتشغيل الصوت', 'Tap for sound'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5)),
                    ]),
                  ),
                ),
              ),
            ),
          if (_error == null && shown) ...[
            if (!(_waiting || !_ready))
              Center(
                child: Material(
                  color: Colors.black54,
                  shape: const CircleBorder(),
                  child: InkWell(
                    key: const ValueKey('player-play'),
                    customBorder: const CircleBorder(),
                    onTap: _playPause,
                    child: Padding(padding: const EdgeInsets.all(10), child: Icon(_ended ? Icons.replay_rounded : (_playing ? Icons.pause_rounded : Icons.play_arrow_rounded), color: Colors.white, size: 38)),
                  ),
                ),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(10, 14, 6, 2),
                decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Color(0xCC000000)])),
                // The bar reads left → right like every video player.
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Row(children: [
                    Text(clock(pos), style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
                    Expanded(
                      child: SizedBox(
                        height: 30,
                        child: Stack(alignment: Alignment.center, children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: CustomPaint(size: const Size(double.infinity, 4), painter: _BarPainter(buffered: _buf, marks: [if (_dur > 0) for (final c in parts) num0(c['t']) / _dur])),
                          ),
                          SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 4,
                              activeTrackColor: Fy.primaryLight,
                              inactiveTrackColor: Colors.transparent,
                              thumbColor: Colors.white,
                              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                              trackShape: const RectangularSliderTrackShape(),
                            ),
                            child: Slider(
                              key: const ValueKey('player-seek'),
                              value: _dur > 0 ? pos.clamp(0, _dur).toDouble() : 0,
                              max: _dur > 0 ? _dur : 1,
                              onChangeStart: (v) => setState(() => _drag = v),
                              onChanged: _dur > 0 ? (v) => setState(() => _drag = v) : null,
                              onChangeEnd: (v) {
                                setState(() => _drag = null);
                                _seek(v);
                              },
                            ),
                          ),
                        ]),
                      ),
                    ),
                    Text(clock(_dur), style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w800)),
                    IconButton(
                      key: const ValueKey('player-full'),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _fullScreen(!_full),
                      icon: Icon(_full ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded, color: Colors.white),
                    ),
                  ]),
                ),
              ),
            ),
            if (_full)
              PositionedDirectional(
                top: 6,
                end: 6,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(onPressed: _speedMenu, icon: const Icon(Icons.speed_rounded, color: Colors.white)),
                  IconButton(onPressed: _qualityMenu, icon: const Icon(Icons.hd_rounded, color: Colors.white)),
                ]),
              ),
          ],
        ]),
      ),
    );
  }
}

class _BarPainter extends CustomPainter {
  _BarPainter({required this.buffered, required this.marks});
  final double buffered;
  final List<double> marks;
  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(2));
    canvas.drawRRect(r, Paint()..color = Colors.white24);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, size.width * buffered.clamp(0, 1), size.height), const Radius.circular(2)), Paint()..color = Colors.white38);
    for (final m in marks) {
      if (m <= 0 || m >= 1) continue;
      canvas.drawRect(Rect.fromLTWH(size.width * m - 1.5, -1, 3, size.height + 2), Paint()..color = Colors.black);
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) => old.buffered != buffered || old.marks.length != marks.length;
}

class _Pill extends StatelessWidget {
  const _Pill({super.key, required this.icon, required this.label, required this.onTap, this.on = false});
  final IconData icon;
  final String label;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    return Material(
      color: on ? Fy.primary.withValues(alpha: p.dark ? .25 : .10) : p.surface,
      shape: StadiumBorder(side: BorderSide(color: on ? Fy.primary : p.border)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 18, color: on ? Fy.primaryLight : p.text2),
            const SizedBox(width: 6),
            Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: p.text))),
          ]),
        ),
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.ar, required this.code, required this.youtubeId, required this.onRetry});
  final bool ar;
  final int code;
  final String youtubeId;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) {
    // 100 = removed or private; 101/150 = the owner disabled playing outside YouTube.
    final gone = code == 100;
    final text = gone
        ? (ar ? 'هذا الفيديو غير متاح الآن.' : 'This video is not available now.')
        : (code == 101 || code == 150)
            ? (ar ? 'هذا الفيديو يفتح من يوتيوب فقط.' : 'This video opens on YouTube only.')
            : (ar ? 'تعذر تشغيل الفيديو. تحقق من الإنترنت.' : 'Could not play the video. Check the internet.');
    return ColoredBox(
      color: const Color(0xFF131418),
      child: Center(
        child: SingleChildScrollView(
         child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.wifi_tethering_error_rounded, color: Colors.white70, size: 28),
          const SizedBox(height: 4),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800))),
          const SizedBox(height: 6),
          Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
            if (!gone) FilledButton(key: const ValueKey('player-retry'), style: FilledButton.styleFrom(backgroundColor: Fy.primary), onPressed: onRetry, child: Text(ar ? 'إعادة المحاولة' : 'Retry')),
            if (!gone)
              OutlinedButton(
                style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white54)),
                onPressed: () => launchUrl(Uri.parse('https://youtu.be/$youtubeId'), mode: LaunchMode.externalApplication),
                child: Text(ar ? 'فتح في يوتيوب' : 'Open in YouTube'),
              ),
          ]),
         ]),
        ),
      ),
    );
  }
}

/// While the video loads: circles drift up and pop when touched, so the
/// wait is something to do instead of a frozen picture (owner 22-12c).
class WaitPlay extends StatefulWidget {
  const WaitPlay({super.key, required this.ar, this.first = true});
  final bool ar, first;
  @override
  State<WaitPlay> createState() => _WaitPlayState();
}

class _Bubble {
  _Bubble(this.x, this.size, this.speed, this.phase);
  double x, size, speed, phase;
  double popped = -1; // the clock value when it was popped
}

class _WaitPlayState extends State<WaitPlay> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 60))..repeat();
  final _rnd = math.Random(7);
  late final _bubbles = [for (var i = 0; i < 10; i++) _Bubble(.08 + (i * .14) % .86, 26 + _rnd.nextDouble() * 22, .10 + _rnd.nextDouble() * .10, _rnd.nextDouble())];

  /// An upright picture is tall: more circles, bigger ones for the thumb.
  bool _tall = false;
  Iterable<_Bubble> get _shown => _bubbles.take(_tall ? 10 : 7);
  double _size(_Bubble b) => b.size * (_tall ? 1.35 : 1);
  int _score = 0;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  double _y(_Bubble b, double t) => 1.15 - ((t * b.speed + b.phase) % 1) * 1.4; // bottom → top, again and again

  void _tap(Offset at, Size box) {
    final t = _c.value * 60;
    for (final b in _shown) {
      if (b.popped >= 0) continue;
      final c = Offset(b.x * box.width, _y(b, t) * box.height);
      if ((c - at).distance <= _size(b) * .5 + 12) {
        HapticFeedback.selectionClick();
        setState(() {
          b.popped = t;
          _score++;
        });
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final size = Size(box.maxWidth, box.maxHeight);
      _tall = size.height > size.width * 1.2;
      return GestureDetector(
        key: const ValueKey('wait-play'),
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => _tap(d.localPosition, size),
        child: ColoredBox(
          color: widget.first ? const Color(0x99131418) : const Color(0x66131418),
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) {
              final t = _c.value * 60;
              for (final b in _shown) {
                // A popped circle comes back from the bottom a moment later.
                if (b.popped >= 0 && t - b.popped > .45) {
                  b.popped = -1;
                  b.phase = (1 - (t * b.speed) % 1 + .02) % 1;
                  b.x = .08 + _rnd.nextDouble() * .84;
                }
              }
              return Stack(children: [
                for (final b in _shown)
                  Positioned(
                    left: b.x * size.width - _size(b) / 2 + math.sin(t * 1.3 + b.phase * 6) * 6,
                    top: _y(b, t) * size.height - _size(b) / 2,
                    child: Builder(builder: (_) {
                      final k = b.popped < 0 ? 0.0 : ((t - b.popped) / .45).clamp(0.0, 1.0);
                      return Opacity(
                        opacity: 1 - k,
                        child: Transform.scale(
                          scale: 1 + k * .9,
                          child: Container(
                            width: _size(b),
                            height: _size(b),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Fy.primary.withValues(alpha: .55),
                              border: Border.all(color: Colors.white.withValues(alpha: .75), width: 1.5),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                Align(
                  alignment: const Alignment(0, -.1),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.6, color: Colors.white)),
                    const SizedBox(height: 10),
                    Text(widget.ar ? 'الشرح يتجهّز…' : 'Getting the video ready…', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14)),
                    const SizedBox(height: 2),
                    Text(
                      _score == 0 ? (widget.ar ? 'فرقع الدوائر لين يبدأ' : 'Pop the circles meanwhile') : (widget.ar ? 'فرقعت $_score 👏' : 'Popped $_score 👏'),
                      key: const ValueKey('wait-score'),
                      style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700, fontSize: 12),
                    ),
                  ]),
                ),
              ]);
            },
          ),
        ),
      );
    });
  }
}

/// One video in a list: its picture from YouTube, the length, the title,
/// the description and how many parts it has.
class TutorialTile extends StatelessWidget {
  const TutorialTile({super.key, required this.video, required this.lang, required this.onTap, this.compact = false});
  final Map<String, dynamic> video;
  final String lang;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    final ar = lang != 'en';
    final title = str(video[ar ? 'title_ar' : 'title_en'], str(video['title_ar']));
    final parts = video['chapters'] is List ? (video['chapters'] as List).length : 0;
    final dur = num0(video['duration_sec']);
    // The name first: whole, on one line of its own over the full width of
    // the card (owner 25-12c — beside the picture a long name became tiny).
    final name = OneLineTitle(title, key: const ValueKey('tile-title'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: compact ? 15 : 17, height: 1.5, color: p.text));
    final count = parts == 0
        ? null
        : Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.format_list_bulleted_rounded, size: 15, color: p.text2),
            const SizedBox(width: 5),
            Text(ar ? '$parts أجزاء' : '$parts parts', style: TextStyle(color: p.text2, fontSize: 12.5, fontWeight: FontWeight.w700)),
          ]);
    final play = Container(
      width: compact ? 30 : 46,
      height: compact ? 30 : 46,
      decoration: BoxDecoration(color: Fy.primary, shape: BoxShape.circle, boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 12, offset: Offset(0, 3))]),
      child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: compact ? 21 : 32),
    );
    final picture = Stack(fit: StackFit.expand, children: [
      Image.network(str(video['thumb']), fit: BoxFit.cover, errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFF131418))),
      Center(child: play),
      if (dur > 0)
        Positioned(
          right: 6,
          bottom: 6,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(7)),
            child: Text(clock(dur), style: TextStyle(color: Colors.white, fontSize: compact ? 10.5 : 12.5, fontWeight: FontWeight.w800)),
          ),
        ),
    ]);
    return Material(
      color: p.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Ink(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: p.border)),
          child: compact
              ? Padding(
                  padding: const EdgeInsets.all(10),
                  child: Row(children: [
                    ClipRRect(borderRadius: BorderRadius.circular(11), child: SizedBox(width: 88, height: 50, child: picture)),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [name, ?count])),
                  ]),
                )
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  ClipRRect(
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(17)),
                    child: AspectRatio(aspectRatio: 2.05, child: picture),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 9, 14, 11),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [name, ?count]),
                  ),
                ]),
        ),
      ),
    );
  }
}

/// A lesson's name on one line, always whole (owner 25-12c): it may shrink a
/// little; a name too long for that slides slowly to its end and back, so it
/// is never cut and never too small to read.
class OneLineTitle extends StatefulWidget {
  const OneLineTitle(this.text, {super.key, required this.style, this.least = .8});
  final String text;
  final TextStyle style;
  final double least;
  @override
  State<OneLineTitle> createState() => _OneLineTitleState();
}

class _OneLineTitleState extends State<OneLineTitle> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this);
  double _extra = 0;

  void _slide(double extra) {
    if ((extra - _extra).abs() < 1) return;
    _extra = extra;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_extra <= 0) return _c.stop();
      _c.duration = Duration(milliseconds: 3200 + (_extra * 34).round());
      _c.repeat(reverse: true);
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final style = DefaultTextStyle.of(context).style.merge(widget.style);
        final dir = Directionality.of(context);
        final painter = TextPainter(text: TextSpan(text: widget.text, style: style), textDirection: dir, maxLines: 1, textScaler: MediaQuery.textScalerOf(context))..layout();
        final need = painter.width + 1;
        painter.dispose();
        final scale = need <= box.maxWidth ? 1.0 : (box.maxWidth / need).clamp(widget.least, 1.0);
        final small = style.copyWith(fontSize: (style.fontSize ?? 14) * scale);
        final extra = need * scale - box.maxWidth;
        final still = extra <= .5 || MediaQuery.disableAnimationsOf(context);
        _slide(still ? 0 : extra);
        final line = Text(widget.text, maxLines: 1, softWrap: false, overflow: TextOverflow.visible, style: small);
        if (extra <= .5) return line;
        if (still) return FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: line);
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, child) {
              // Rests at both ends long enough to be read.
              final x = Curves.easeInOut.transform(((_c.value - .22) / .56).clamp(0.0, 1.0)) * extra;
              return Transform.translate(offset: Offset(dir == TextDirection.rtl ? x : -x, 0), child: child);
            },
            child: line,
          ),
        );
      });
}
