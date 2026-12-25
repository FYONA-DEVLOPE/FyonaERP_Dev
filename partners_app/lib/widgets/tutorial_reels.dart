import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/format.dart';
import 'tutorial_player.dart';

/// The tutorials shown like reels (owner 25-12): on a phone each lesson
/// fills the screen upright, the next one is a swipe away, the caption opens
/// over a dimmed picture and one «⋮» button holds captions, speed, quality
/// and stepping. On a computer the upright picture sits on the left and the
/// same controls, with the lesson's name and text, on the right.
///
/// The same file serves the users' app and the marketers' app.

/// Languages offered for captions (the video's own track when it has one,
/// otherwise the translation of its first track).
const kCaptionLanguages = <(String, String)>[
  ('ar', 'العربية'), ('en', 'English'), ('fr', 'Français'), ('tr', 'Türkçe'), ('ur', 'اردو'),
  ('fa', 'فارسی'), ('hi', 'हिन्दी'), ('bn', 'বাংলা'), ('id', 'Bahasa Indonesia'), ('ms', 'Bahasa Melayu'),
  ('es', 'Español'), ('pt', 'Português'), ('de', 'Deutsch'), ('it', 'Italiano'), ('nl', 'Nederlands'),
  ('ru', 'Русский'), ('uk', 'Українська'), ('pl', 'Polski'), ('ro', 'Română'), ('el', 'Ελληνικά'),
  ('sv', 'Svenska'), ('no', 'Norsk'), ('da', 'Dansk'), ('fi', 'Suomi'), ('cs', 'Čeština'),
  ('hu', 'Magyar'), ('bg', 'Български'), ('sr', 'Српски'), ('hr', 'Hrvatski'), ('sq', 'Shqip'),
  ('zh-Hans', '中文 (简体)'), ('zh-Hant', '中文 (繁體)'), ('ja', '日本語'), ('ko', '한국어'), ('vi', 'Tiếng Việt'),
  ('th', 'ไทย'), ('fil', 'Filipino'), ('sw', 'Kiswahili'), ('am', 'አማርኛ'), ('so', 'Soomaali'),
  ('ha', 'Hausa'), ('ku', 'Kurdî'), ('ps', 'پښتو'), ('az', 'Azərbaycanca'), ('kk', 'Қазақша'),
  ('uz', 'Oʻzbekcha'), ('ta', 'தமிழ்'), ('te', 'తెలుగు'), ('ml', 'മലയാളം'), ('ne', 'नेपाली'),
  ('si', 'සිංහල'), ('my', 'မြန်မာ'), ('km', 'ខ្មែរ'), ('af', 'Afrikaans'),
];

const kReelSpeeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

/// What the viewer chose, kept while the app is open so the next lesson
/// plays the same way.
abstract final class ReelPrefs {
  /// '' = off, until the viewer turns them on himself (owner 25-12c); else
  /// a language code.
  static String captions = '';
  static double rate = 1;
  static String quality = 'auto';

  static void reset() {
    captions = '';
    rate = 1;
    quality = 'auto';
  }
}

/// The first [count] words of a caption, as shown under a playing lesson.
String reelFirstWords(String text, [int count = 4]) {
  final words = text.trim().split(RegExp(r'\s+'))..removeWhere((w) => w.isEmpty);
  return words.length <= count ? words.join(' ') : words.take(count).join(' ');
}

bool _more(String text) => text.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length > 4;

class TutorialReelsScreen extends StatefulWidget {
  const TutorialReelsScreen({
    super.key,
    required this.videos,
    required this.index,
    required this.lang,
    required this.engine,
    this.accent = const Color(0xFFA51230),
  });

  /// The lessons of the section, in their order.
  final List<Map<String, dynamic>> videos;
  final int index;
  final String lang;
  final EngineFactory engine;
  final Color accent;

  @override
  State<TutorialReelsScreen> createState() => _TutorialReelsScreenState();
}

class _TutorialReelsScreenState extends State<TutorialReelsScreen> {
  late int _i = widget.index.clamp(0, widget.videos.length - 1);
  late final _pages = PageController(initialPage: _i);
  final _wideReel = GlobalKey<ReelState>();

  bool get _ar => widget.lang != 'en';
  String _t(String ar, String en) => _ar ? ar : en;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _pages.dispose();
    super.dispose();
  }

  void _go(int i) {
    if (i < 0 || i >= widget.videos.length || i == _i) return;
    setState(() => _i = i);
  }

  @override
  Widget build(BuildContext context) => Theme(
        data: ThemeData(brightness: Brightness.dark, useMaterial3: true, fontFamily: 'Cairo'),
        child: DefaultTextStyle.merge(
          style: const TextStyle(fontFamily: 'Cairo', color: Colors.white),
          child: Scaffold(
            backgroundColor: Colors.black,
            body: LayoutBuilder(builder: (context, box) => box.maxWidth >= 900 && box.maxWidth > box.maxHeight ? _wide(context, box) : _phone(context)),
          ),
        ),
      );

  // ── phone: one lesson a page, swiped up and down ──
  Widget _phone(BuildContext context) => PageView.builder(
        key: const ValueKey('reels'),
        controller: _pages,
        scrollDirection: Axis.vertical,
        itemCount: widget.videos.length,
        onPageChanged: (i) {
          HapticFeedback.selectionClick();
          setState(() => _i = i);
        },
        itemBuilder: (context, i) => Reel(
          key: ValueKey('reel-${widget.videos[i]['id'] ?? i}'),
          video: widget.videos[i],
          lang: widget.lang,
          engine: widget.engine,
          accent: widget.accent,
          active: i == _i,
          place: '${i + 1} / ${widget.videos.length}',
          onBack: () => Navigator.of(context).maybePop(),
          onEnded: () {
            if (i + 1 < widget.videos.length) _pages.nextPage(duration: const Duration(milliseconds: 320), curve: Curves.easeOut);
          },
        ),
      );

  // ── computer: the upright picture on the left, everything else on the right ──
  Widget _wide(BuildContext context, BoxConstraints box) {
    final v = widget.videos[_i];
    final title = str(v[_ar ? 'title_ar' : 'title_en'], str(v['title_ar']));
    final about = str(v[_ar ? 'about_ar' : 'about_en'], str(v['about_ar']));
    final h = box.maxHeight - 32;
    final w = (h * 9 / 16).clamp(240.0, box.maxWidth * .5);
    return Row(textDirection: TextDirection.ltr, children: [
      Padding(
        padding: const EdgeInsets.all(16),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: SizedBox(
            width: w,
            height: h,
            child: Reel(
              key: _wideReel,
              // a new lesson is a new player
              reelKey: ValueKey(v['id'] ?? _i),
              video: v,
              lang: widget.lang,
              engine: widget.engine,
              accent: widget.accent,
              active: true,
              bare: true,
              onChanged: () {
                if (mounted) setState(() {});
              },
              onEnded: () => _go(_i + 1),
            ),
          ),
        ),
      ),
      Expanded(
        child: Directionality(
          textDirection: _ar ? TextDirection.rtl : TextDirection.ltr,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 16, 24, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                _RoundButton(key: const ValueKey('reel-back'), icon: Icons.arrow_back_rounded, tip: _t('رجوع إلى الشروحات', 'Back to the tutorials'), onTap: () => Navigator.of(context).maybePop()),
                const SizedBox(width: 12),
                Expanded(child: Text(_t('الشروحات التعليمية', 'Tutorials'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: Colors.white70))),
                Text('${_i + 1} / ${widget.videos.length}', style: const TextStyle(color: Colors.white54, fontWeight: FontWeight.w800)),
                const SizedBox(width: 10),
                _RoundButton(key: const ValueKey('reel-prev'), icon: Icons.keyboard_arrow_up_rounded, tip: _t('الدرس السابق', 'Previous lesson'), onTap: _i > 0 ? () => _go(_i - 1) : null),
                const SizedBox(width: 6),
                _RoundButton(key: const ValueKey('reel-next'), icon: Icons.keyboard_arrow_down_rounded, tip: _t('الدرس التالي', 'Next lesson'), onTap: _i + 1 < widget.videos.length ? () => _go(_i + 1) : null),
              ]),
              const SizedBox(height: 18),
              Expanded(
                child: ListView(children: [
                  Text(title, key: const ValueKey('reel-title'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 24, height: 1.4)),
                  if (about.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(about, key: const ValueKey('reel-about'), style: const TextStyle(color: Colors.white70, fontSize: 15, height: 1.8)),
                  ],
                  const SizedBox(height: 20),
                  if (_wideReel.currentState != null) ReelSettings(reel: _wideReel.currentState!, accent: widget.accent),
                ]),
              ),
            ]),
          ),
        ),
      ),
    ]);
  }
}

/// One lesson. Only the [active] one holds a player; the others show their
/// picture, so swiping past them costs nothing.
class Reel extends StatefulWidget {
  const Reel({
    super.key,
    this.reelKey,
    required this.video,
    required this.lang,
    required this.engine,
    required this.accent,
    required this.active,
    this.bare = false,
    this.place = '',
    this.onBack,
    this.onEnded,
    this.onChanged,
  });
  final Key? reelKey;
  final Map<String, dynamic> video;
  final String lang;
  final EngineFactory engine;
  final Color accent;
  final bool active;

  /// The computer's picture: no caption, back or «⋮» over it (they are beside it).
  final bool bare;
  final String place;
  final VoidCallback? onBack, onEnded, onChanged;

  @override
  State<Reel> createState() => ReelState();
}

class ReelState extends State<Reel> {
  TutorialEngine? _engine;
  StreamSubscription<Map<String, dynamic>>? _sub;
  bool ready = false, playing = false, started = false, waiting = true, muted = false, boost = false, captionOpen = false;
  bool _resume = false;
  int? error;
  double pos = 0, dur = 0, rate = ReelPrefs.rate;
  String quality = '', captions = '';
  List<String> levels = const [];
  String? _flash;
  Timer? _flashOff;
  double? _drag;

  bool get ar => widget.lang != 'en';
  String t(String a, String e) => ar ? a : e;
  String get title => str(widget.video[ar ? 'title_ar' : 'title_en'], str(widget.video['title_ar']));
  List<Map<String, dynamic>> get parts => [if (widget.video['chapters'] is List) for (final c in widget.video['chapters'] as List) if (c is Map) map(c)];
  String get about => str(widget.video[ar ? 'about_ar' : 'about_en'], str(widget.video['about_ar']));

  @override
  void initState() {
    super.initState();
    if (widget.active) _open();
  }

  @override
  void didUpdateWidget(Reel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget;
    final other = old.reelKey != widget.reelKey || old.video['youtube_id'] != widget.video['youtube_id'];
    if (other || old.active != widget.active) {
      _close();
      if (widget.active) _open();
    }
  }

  void _open() {
    ready = started = playing = muted = boost = captionOpen = false;
    waiting = true;
    error = null;
    pos = dur = 0;
    levels = const [];
    rate = ReelPrefs.rate;
    captions = '';
    final e = _engine = widget.engine(str(widget.video['youtube_id']), widget.lang);
    _sub = e.events.listen(_on);
  }

  void _close() {
    _sub?.cancel();
    _sub = null;
    _engine?.dispose();
    _engine = null;
  }

  @override
  void dispose() {
    _flashOff?.cancel();
    _close();
    super.dispose();
  }

  void _set(VoidCallback change) {
    if (!mounted) return;
    setState(change);
    widget.onChanged?.call();
  }

  void _on(Map<String, dynamic> e) {
    switch (str(e['t'])) {
      case 'ready':
        _set(() {
          ready = true;
          dur = num0(e['dur']);
        });
        // The lesson starts the way the viewer left the last one.
        if (ReelPrefs.rate != 1) _engine?.send('rate', ReelPrefs.rate);
        if (ReelPrefs.quality != 'auto') _engine?.send('quality', ReelPrefs.quality);
        // Said also when off: YouTube may start them by its own memory.
        _engine?.send('cc', ReelPrefs.captions);
      case 'state':
        final s = num0(e['s']).toInt();
        _set(() {
          playing = s == 1;
          waiting = s == 3 || s == -1 || s == 5;
          if (s == 1) {
            started = true;
            error = null;
          }
          if (e['levels'] is List) levels = [for (final x in e['levels'] as List) if (kQualityNames.containsKey(x)) str(x)];
        });
        if (s == 0) widget.onEnded?.call();
      case 'time':
        _set(() {
          if (_drag == null) pos = num0(e['pos']);
          if (num0(e['dur']) > 0) dur = num0(e['dur']);
          if (!boost) rate = num0(e['rate']) == 0 ? 1 : num0(e['rate']);
          quality = str(e['q']);
        });
      case 'quality':
        _set(() => quality = str(e['q']));
      case 'cc':
        _set(() => captions = str(e['lang']));
      case 'muted':
        _set(() => muted = true);
      case 'error':
        _set(() {
          error = num0(e['code']).toInt();
          waiting = false;
        });
    }
  }

  // ── what the viewer can do ──
  void playPause() {
    if (!ready) return;
    if (muted) return unmute();
    _engine?.send(playing ? 'pause' : 'play');
    _show(playing ? 'pause' : 'play');
  }

  void unmute() {
    _engine?.send('unmute');
    _set(() => muted = false);
  }

  void seek(double to) {
    if (!ready) return;
    final at = to.clamp(0.0, dur > 0 ? dur : to).toDouble();
    _engine?.send('seek', at);
    _set(() => pos = at);
  }

  void step(int seconds) {
    seek(pos + seconds);
    _show(seconds > 0 ? 'fwd' : 'back');
  }

  void setRate(double r) {
    ReelPrefs.rate = r;
    _engine?.send('rate', r);
    _set(() => rate = r);
  }

  void setQuality(String q) {
    ReelPrefs.quality = q;
    _engine?.send('quality', q);
    _set(() {});
  }

  void setCaptions(String code) {
    ReelPrefs.captions = code;
    _engine?.send('cc', code);
    _set(() => captions = code);
  }

  /// Held on the right side: one and a half times the speed until released.
  void _boost(bool on) {
    if (!ready || on == boost) return;
    if (on) HapticFeedback.mediumImpact();
    _engine?.send('rate', on ? 1.5 : ReelPrefs.rate);
    _set(() => boost = on);
  }

  void _caption(bool open) {
    if (open == captionOpen) return;
    if (open) {
      _resume = playing;
      if (playing) _engine?.send('pause');
    } else if (_resume) {
      _engine?.send('play');
    }
    _set(() => captionOpen = open);
  }

  void _show(String what) {
    _flashOff?.cancel();
    _set(() => _flash = what);
    _flashOff = Timer(const Duration(milliseconds: 550), () => _set(() => _flash = null));
  }

  void _retry() {
    _close();
    _set(_open);
  }

  Future<void> _settings() => showModalBottomSheet<void>(
        context: context,
        backgroundColor: const Color(0xFF17181C),
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (_) => SafeArea(
          child: Directionality(
            textDirection: ar ? TextDirection.rtl : TextDirection.ltr,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .7),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Container(width: 40, height: 4, margin: const EdgeInsets.only(bottom: 12), decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2))),
                  ReelSettings(reel: this, accent: widget.accent),
                ]),
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final thumb = str(widget.video['thumb']);
    final e = _engine;
    final frame = _frame(context);
    return Stack(fit: StackFit.expand, children: [
      const ColoredBox(color: Colors.black),
      // The lesson's picture, until its player shows the first frame.
      if (thumb.isNotEmpty && (e == null || !ready)) Opacity(opacity: .55, child: Image.network(thumb, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink())),
      Positioned.fromRelativeRect(rect: frame, child: SizedBox.expand(key: const ValueKey('reel-frame'), child: e == null ? null : IgnorePointer(child: e.view()))),
      // One layer takes every touch: a tap plays or pauses, two taps step,
      // a hold on the right side speeds up; up and down are left to the pager.
      Positioned.fill(
        child: LayoutBuilder(
          builder: (context, box) => GestureDetector(
            key: const ValueKey('reel-touch'),
            behavior: HitTestBehavior.opaque,
            onTap: playPause,
            onDoubleTapDown: (d) => step(d.localPosition.dx > box.maxWidth / 2 ? 10 : -10),
            onDoubleTap: () {},
            onLongPressStart: (d) {
              if (d.localPosition.dx > box.maxWidth / 2) _boost(true);
            },
            onLongPressEnd: (_) => _boost(false),
            onLongPressCancel: () => _boost(false),
          ),
        ),
      ),
      // Waiting for the lesson: the circles to pop, in the picture's own place
      // (owner 25-12b). A swipe over them still opens the next lesson.
      if (e != null && waiting && error == null && !muted) Positioned.fromRelativeRect(rect: frame, child: WaitPlay(ar: ar, first: !started)),
      if (_flash != null)
        Center(
          child: IgnorePointer(
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: const BoxDecoration(color: Colors.black45, shape: BoxShape.circle),
              child: Icon(switch (_flash) { 'pause' => Icons.pause_rounded, 'fwd' => Icons.forward_10_rounded, 'back' => Icons.replay_10_rounded, _ => Icons.play_arrow_rounded }, color: Colors.white, size: 40),
            ),
          ),
        ),
      if (e != null && ready && !playing && !waiting && _flash == null && error == null && !captionOpen)
        const Center(child: IgnorePointer(child: Icon(Icons.play_arrow_rounded, color: Colors.white70, size: 76))),
      if (boost)
        Positioned(
          top: MediaQuery.paddingOf(context).top + 14,
          left: 0,
          right: 0,
          child: Center(
            child: Container(
              key: const ValueKey('reel-boost'),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.fast_forward_rounded, color: Colors.white, size: 18),
                const SizedBox(width: 6),
                Text(t('السرعة 1.5×', '1.5× speed'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
              ]),
            ),
          ),
        ),
      if (muted)
        Center(
          child: GestureDetector(
            key: const ValueKey('reel-unmute'),
            onTap: unmute,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(24)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.volume_off_rounded, color: Colors.white, size: 20),
                const SizedBox(width: 8),
                Text(t('اضغط لتشغيل الصوت', 'Tap for sound'), style: const TextStyle(fontWeight: FontWeight.w800)),
              ]),
            ),
          ),
        ),
      if (error != null) _errorCard(),
      if (!widget.bare) ..._phoneChrome(context) else _seekBar(context, bottom: 10),
    ]);
  }

  /// Where the picture sits. YouTube draws the channel's name along its top
  /// and the captions along its bottom, so on a phone the top holds our two
  /// buttons and the bottom our name, text and line — nothing of ours is
  /// ever over the captions (owner 25-12b).
  RelativeRect _frame(BuildContext context) {
    if (widget.bare) return const RelativeRect.fromLTRB(0, 0, 0, 40);
    final pad = MediaQuery.paddingOf(context), size = MediaQuery.sizeOf(context);
    final words = MediaQuery.textScalerOf(context).scale(about.isEmpty ? 27 : 52);
    return RelativeRect.fromLTRB(0, size.width > size.height ? 0 : pad.top + 60, 0, pad.bottom + 34 + words + 10);
  }

  Widget _errorCard() => Center(
        child: Container(
          key: const ValueKey('reel-error'),
          margin: const EdgeInsets.all(28),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: const Color(0xE617181C), borderRadius: BorderRadius.circular(20)),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.wifi_off_rounded, color: Colors.white70, size: 34),
            const SizedBox(height: 8),
            Text(
              error == 100 || error == 101 || error == 150
                  ? t('هذا الدرس غير متاح الآن.', 'This lesson is not available now.')
                  : t('تعذر تشغيل الدرس. تحقق من الإنترنت.', 'The lesson could not play. Check the internet.'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w800, height: 1.6),
            ),
            const SizedBox(height: 10),
            FilledButton(
              key: const ValueKey('reel-retry'),
              style: FilledButton.styleFrom(backgroundColor: widget.accent, foregroundColor: Colors.white),
              onPressed: _retry,
              child: Text(t('إعادة المحاولة', 'Retry'), style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w800)),
            ),
          ]),
        ),
      );

  Widget _seekBar(BuildContext context, {required double bottom}) {
    final shown = _drag ?? pos;
    final f = dur > 0 ? (shown / dur).clamp(0.0, 1.0) : 0.0;
    return Positioned(
      left: 14,
      right: 14,
      bottom: bottom,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: LayoutBuilder(
          builder: (context, box) {
            double at(double dx) => dur * (dx / box.maxWidth).clamp(0.0, 1.0);
            return GestureDetector(
              key: const ValueKey('reel-seek'),
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => seek(at(d.localPosition.dx)),
              onHorizontalDragStart: (d) => _set(() => _drag = at(d.localPosition.dx)),
              onHorizontalDragUpdate: (d) => _set(() => _drag = at(d.localPosition.dx)),
              onHorizontalDragEnd: (_) {
                final to = _drag;
                _drag = null;
                if (to != null) seek(to);
              },
              child: SizedBox(
                height: 26,
                child: Column(mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (_drag != null) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('${clock(shown)} / ${clock(dur)}', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12))),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: SizedBox(
                      height: _drag != null ? 6 : 3,
                      child: Stack(children: [
                        const Positioned.fill(child: ColoredBox(color: Colors.white24)),
                        FractionallySizedBox(widthFactor: f, alignment: Alignment.centerLeft, child: ColoredBox(color: widget.accent, child: const SizedBox.expand())),
                      ]),
                    ),
                  ),
                ]),
              ),
            );
          },
        ),
      ),
    );
  }

  // Corners stay light: one back button, one «⋮», the caption at the bottom.
  List<Widget> _phoneChrome(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final text = about;
    return [
      // The caption opened: the lesson waits, the picture dims, the words stand out.
      if (captionOpen)
        Positioned.fill(
          child: GestureDetector(
            key: const ValueKey('reel-caption-full'),
            behavior: HitTestBehavior.opaque,
            onTap: () => _caption(false),
            child: ColoredBox(
              color: Colors.black.withValues(alpha: .72),
              child: SafeArea(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 80, 20, 40),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                      Text(title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 20, height: 1.5)),
                      const SizedBox(height: 10),
                      Text(text, style: const TextStyle(fontSize: 15.5, height: 1.9, color: Colors.white)),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      if (!captionOpen)
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: IgnorePointer(
            child: Container(
              height: _frame(context).bottom,
              decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Color(0xB3000000)])),
            ),
          ),
        ),
      if (!captionOpen)
        Positioned(
          left: 16,
          right: 16,
          bottom: pad.bottom + 34,
          child: GestureDetector(
            key: const ValueKey('reel-caption'),
            behavior: HitTestBehavior.opaque,
            onTap: text.isEmpty ? null : () => _caption(true),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              OneLineTitle(title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17, shadows: [Shadow(blurRadius: 8)])),
              if (text.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(text: reelFirstWords(text)),
                      if (_more(text)) TextSpan(text: t(' … المزيد', ' … more'), style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w800)),
                    ]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, height: 1.6, shadows: [Shadow(blurRadius: 8)]),
                  ),
                ),
            ]),
          ),
        ),
      if (!captionOpen) _seekBar(context, bottom: pad.bottom + 8),
      PositionedDirectional(
        top: pad.top + 10,
        start: 12,
        child: _RoundButton(key: const ValueKey('reel-back'), icon: Icons.arrow_back_rounded, tip: t('رجوع إلى الشروحات', 'Back to the tutorials'), onTap: widget.onBack),
      ),
      if (!captionOpen)
        PositionedDirectional(
          top: pad.top + 10,
          end: 12,
          child: _RoundButton(key: const ValueKey('reel-more'), icon: Icons.more_vert_rounded, tip: t('خيارات العرض', 'Viewing options'), onTap: _settings),
        ),
    ];
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({super.key, required this.icon, required this.tip, this.onTap});
  final IconData icon;
  final String tip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tip,
        child: Material(
          color: Colors.black45,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap == null
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    onTap!();
                  },
            child: Padding(padding: const EdgeInsets.all(10), child: Icon(icon, color: onTap == null ? Colors.white30 : Colors.white, size: 24)),
          ),
        ),
      );
}

/// Captions, speed, quality and stepping — the phone's «⋮» sheet and the
/// computer's side panel are this same block.
class ReelSettings extends StatefulWidget {
  const ReelSettings({super.key, required this.reel, required this.accent});
  final ReelState reel;
  final Color accent;

  @override
  State<ReelSettings> createState() => _ReelSettingsState();
}

class _ReelSettingsState extends State<ReelSettings> {
  /// One list at a time (owner 25-12c): a row shows its name and what is
  /// chosen; a tap opens its own list under it and closes the other.
  String? _open;

  ReelState get r => widget.reel;

  Widget _choice(String key, String label, bool on, VoidCallback onTap) => InkWell(
        key: ValueKey(key),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
          if (mounted) setState(() {});
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(children: [
            Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: 'Cairo', fontWeight: on ? FontWeight.w900 : FontWeight.w700, fontSize: 14, color: on ? Colors.white : Colors.white70))),
            AnimatedOpacity(
              duration: const Duration(milliseconds: 160),
              opacity: on ? 1 : 0,
              child: Icon(Icons.check_circle_rounded, size: 20, color: Color.lerp(widget.accent, Colors.white, .35)),
            ),
          ]),
        ),
      );

  Widget _group(String key, IconData icon, String label, String value, List<Widget> Function() items) {
    final open = _open == key;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: open ? Colors.white.withValues(alpha: .09) : Colors.white.withValues(alpha: .05),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: open ? widget.accent : Colors.white10),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          InkWell(
            key: ValueKey('set-$key'),
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _open = open ? null : key);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              child: Row(children: [
                Icon(icon, size: 21, color: Colors.white70),
                const SizedBox(width: 12),
                Text(label, style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w800, fontSize: 14.5, color: Colors.white)),
                const SizedBox(width: 12),
                Expanded(child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end, style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w700, fontSize: 13, color: Colors.white60))),
                const SizedBox(width: 6),
                AnimatedRotation(turns: open ? .5 : 0, duration: const Duration(milliseconds: 220), child: const Icon(Icons.keyboard_arrow_down_rounded, size: 22, color: Colors.white60)),
              ]),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !open
                ? const SizedBox(width: double.infinity)
                : ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 264),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: items()),
                    ),
                  ),
          ),
        ]),
      ),
    );
  }

  Widget _step(String key, IconData icon, String tip, VoidCallback onTap) => Tooltip(
        message: tip,
        child: Material(
          color: Colors.white10,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey(key),
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
              if (mounted) setState(() {});
            },
            child: Padding(padding: const EdgeInsets.all(11), child: Icon(icon, size: 24, color: Colors.white)),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final t = r.t;
    final wanted = ReelPrefs.captions;
    final off = t('موقفة', 'Off'), auto = t('تلقائية', 'Auto');
    final langs = [const ('ar', 'العربية'), const ('en', 'English'), for (final l in kCaptionLanguages) if (l.$1 != 'ar' && l.$1 != 'en') l];
    String speed(double s) => s == 1 ? t('عادية', 'Normal') : '${s.toString().replaceAll(RegExp(r'\.0$'), '')}×';
    String part(int i) => str(r.parts[i][r.ar ? 'title_ar' : 'title_en'], str(r.parts[i]['title_ar']));
    final at = r.parts.isEmpty ? -1 : partAt(r.parts, r.pos);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      _group('captions', Icons.closed_caption_rounded, t('الترجمة', 'Captions'),
          langs.firstWhere((l) => l.$1 == wanted, orElse: () => ('', off)).$2,
          () => [
                _choice('cc-off', off, wanted.isEmpty, () => r.setCaptions('')),
                for (final l in langs) _choice('cc-${l.$1}', l.$2, wanted == l.$1, () => r.setCaptions(l.$1)),
              ]),
      _group('speed', Icons.speed_rounded, t('سرعة الشرح', 'Speed'), speed(ReelPrefs.rate),
          () => [for (final s in kReelSpeeds) _choice('speed-$s', speed(s), (ReelPrefs.rate - s).abs() < .01, () => r.setRate(s))]),
      _group('quality', Icons.high_quality_rounded, t('جودة الفيديو', 'Quality'), ReelPrefs.quality == 'auto' ? auto : (kQualityNames[ReelPrefs.quality] ?? ReelPrefs.quality),
          () => [
                _choice('quality-auto', t('تلقائية حسب الإنترنت', 'Auto, by your internet'), ReelPrefs.quality == 'auto', () => r.setQuality('auto')),
                for (final q in r.levels) _choice('quality-$q', kQualityNames[q] ?? q, ReelPrefs.quality == q, () => r.setQuality(q)),
              ]),
      if (r.parts.isNotEmpty)
        _group('parts', Icons.format_list_bulleted_rounded, t('أجزاء الشرح', 'Parts'), at < 0 ? '${r.parts.length}' : part(at),
            () => [for (var i = 0; i < r.parts.length; i++) _choice('part-$i', '${clock(num0(r.parts[i]['t']))}  ${part(i)}', at == i, () => r.seek(num0(r.parts[i]['t'])))]),
      const SizedBox(height: 6),
      Directionality(
        textDirection: TextDirection.ltr,
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          _step('seek-back', Icons.replay_10_rounded, t('رجوع 10 ثوانٍ', 'Back 10 s'), () => r.step(-10)),
          const SizedBox(width: 18),
          _step('seek-play', r.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, r.playing ? t('إيقاف مؤقت', 'Pause') : t('تشغيل', 'Play'), r.playPause),
          const SizedBox(width: 18),
          _step('seek-fwd', Icons.forward_10_rounded, t('تقدم 10 ثوانٍ', 'Forward 10 s'), () => r.step(10)),
        ]),
      ),
      const SizedBox(height: 8),
      Text('${clock(r.pos)} / ${clock(r.dur)}', textAlign: TextAlign.center, style: const TextStyle(fontFamily: 'Cairo', color: Colors.white54, fontWeight: FontWeight.w700, fontSize: 12.5)),
    ]);
  }
}
