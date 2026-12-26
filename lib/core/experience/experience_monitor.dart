import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';

/// Sends one summary to the monitoring server; true when it was accepted.
typedef ExperienceSender = Future<bool> Function(String url, String key, Map<String, dynamic> summary);

/// How the app itself is doing, as the FYONA monitoring centre reads it
/// (admin request 08-12, «البرومت 9»).
///
/// Everything is counted on the device and leaves as ONE small summary per
/// window (15 minutes by default): how many times each screen was opened and
/// how many times something went wrong — a frozen or stuttering frame, a
/// screen slow to appear, angry repeated taps, a failed load, a failed sync
/// or backup, an error in the code.
///
/// What a summary can never hold: a name, a number, an amount, a note, an id
/// of a customer or an invoice, or anything typed by the user. Screens are
/// route *patterns* (`/business/invoices/:id`), errors are their type and the
/// place in the code only, and the «user» is the random install id — not the
/// account.
///
/// Cost: a few integer additions per frame batch and per tap, one map entry
/// per screen; nothing is written to disk and nothing is sent between windows.
/// The address and key come from the FYONA server with the update check, so
/// the admin switches the reports on or off for every device with no build.
class ExperienceMonitor {
  ExperienceMonitor({ExperienceSender? send, DateTime Function()? clock, bool Function()? inFront})
      : _send = send ?? _post,
        _clock = clock ?? DateTime.now,
        _inFront = inFront ?? _appInFront;

  /// The delivery this build belongs to. The store version stays the same
  /// across deliveries, so without it the monitoring centre cannot tell a
  /// device still running an older build from a fault that came back
  /// (20-12: a computer kept reporting a fault fixed the night before).
  /// Changed with every delivery.
  static const buildMark = '26-12a';

  /// The version as the monitoring centre reads it.
  static String stamped(String version) => '$version ($buildMark)';

  static bool _appInFront() {
    final state = SchedulerBinding.instance.lifecycleState;
    return state == null || state == AppLifecycleState.resumed;
  }

  static final ExperienceMonitor I = ExperienceMonitor();

  static const janksMs = 120; // a frame the eye notices
  static const freezeMs = 1000; // the app stood still
  static const slowScreenMs = 1500; // a screen that took this long to appear
  static const rageTaps = 5, rageWithinMs = 2000;
  static const rageRadius = 48.0;
  static const maxScreens = 60, maxProblems = 40;

  final ExperienceSender _send;
  final DateTime Function() _clock;
  final bool Function() _inFront;

  String? _url, _key;
  int _windowS = 900;
  bool _off = false; // the server said: no reports
  bool _started = false;
  Timer? _timer, _soon;
  DateTime? _startedAt;

  String _version = '?', _user = '';
  String _screen = '*';
  DateTime? _screenAt;

  final Map<String, int> _screens = {};
  final Map<String, _Problem> _problems = {};
  final List<(DateTime, Offset)> _taps = [];

  bool get collecting => !_off;
  bool get configured => _url != null && _key != null;
  String get currentScreen => _screen;

  /// From the update check: `{url, key, window_s}`, or null when the reports
  /// are switched off (everything counted so far is dropped).
  void configure(Object? j) {
    final url = j is Map ? j['url'] : null;
    final key = j is Map ? j['key'] : null;
    if (url is! String || key is! String || key.isEmpty || !url.startsWith('https://')) {
      _url = _key = null;
      _off = true;
      _screen = '*';
      _screens.clear();
      _problems.clear();
      _timer?.cancel();
      _timer = null;
      return;
    }
    final w = j is Map ? int.tryParse('${j['window_s']}') ?? 900 : 900;
    final window = w.clamp(60, 3600);
    final restart = _timer == null || window != _windowS;
    _url = url;
    _key = key;
    _windowS = window;
    _off = false;
    if (restart && _started) _arm();
  }

  void identify({required String version, required String installId}) {
    _version = version;
    _user = installId;
  }

  /// Hooks the engine once: frame timings and taps. Safe to call again.
  void start() {
    if (_started || kIsWeb) return;
    _started = true;
    _startedAt = _clock();
    SchedulerBinding.instance.addTimingsCallback(frames);
    GestureBinding.instance.pointerRouter.addGlobalRoute((e) {
      if (e is PointerDownEvent) tap(e.position);
    });
    if (configured) _arm();
  }

  void _arm() {
    _timer?.cancel();
    _timer = Timer.periodic(Duration(seconds: _windowS), (_) => unawaited(flush()));
  }

  /// A screen came to the front. [pattern] is the route's pattern, never the
  /// opened address.
  void screen(String pattern) {
    if (_off || pattern.isEmpty || pattern == _screen) return;
    _screen = pattern.length > 80 ? pattern.substring(0, 80) : pattern;
    if (_screens.length < maxScreens || _screens.containsKey(_screen)) {
      _screens[_screen] = (_screens[_screen] ?? 0) + 1;
    }
    _taps.clear();
    final at = _screenAt = _clock();
    if (!_started) return;
    final name = _screen;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (_screenAt != at) return;
      final ms = _clock().difference(at).inMilliseconds;
      if (ms >= slowScreenMs) problem('slow_screen', screen: name, worstMs: ms);
    });
  }

  void problem(String kind, {String? screen, String action = '', int worstMs = 0, String? message, String? stack, String? file, int? line, String? func}) {
    if (_off) return;
    final scr = screen ?? _screen;
    final k = '$kind|$scr|$action';
    final p = _problems[k];
    if (p == null) {
      if (_problems.length >= maxProblems) return;
      _problems[k] = _Problem(kind, scr, action, worstMs, message, stack, file, line, func);
    } else {
      p.count++;
      if (worstMs > p.worstMs) p.worstMs = worstMs;
    }
    // Something broke: do not wait a whole window to say so.
    if ((kind == 'exception' || kind == 'crash') && configured && _started && _soon == null) {
      _soon = Timer(Duration(seconds: kind == 'crash' ? 5 : 60), () {
        _soon = null;
        unawaited(flush());
      });
    }
  }

  /// An error in the code: its type and its place — never its text, which
  /// may quote what the user was working on.
  void error(Object e, StackTrace? st, {bool screenLost = false}) {
    if (_off) return;
    // A widget that fails on every frame must cost nothing here: turning
    // each stack into text held the screen's own thread until Android
    // declared the app not responding (24-12). A few per second are
    // described; the rest of the burst is only counted.
    final at = _clock();
    if (_burstAt != null && at.difference(_burstAt!).inMilliseconds < 1000) {
      if (++_burst > 3) {
        _lastError?.count++;
        return;
      }
    } else {
      _burstAt = at;
      _burst = 1;
    }
    final lines = (st?.toString() ?? '').split('\n').where((l) => l.trim().isNotEmpty).take(12).toList();
    String? file, func;
    int? line;
    for (final l in lines) {
      final m = RegExp(r'^#\d+\s+(.+?) \(package:fyona_flutter/(.+?\.dart):(\d+)').firstMatch(l);
      if (m != null) {
        func = m.group(1);
        file = 'lib/${m.group(2)}';
        line = int.tryParse(m.group(3)!);
        break;
      }
    }
    problem(screenLost ? 'crash' : 'exception',
        action: file == null ? '' : '${file.split('/').last}:$line',
        message: e.runtimeType.toString(),
        stack: lines.join('\n'),
        file: file,
        line: line,
        func: func);
    _lastError = _problems['${screenLost ? 'crash' : 'exception'}|$_screen|${file == null ? '' : '${file.split('/').last}:$line'}'];
  }

  DateTime? _burstAt;
  int _burst = 0;
  _Problem? _lastError;

  /// A request the server failed to answer (5xx). [path] is reduced to its
  /// shape: every number or id in it becomes `:id`.
  void loadFailed(String method, String path) {
    if (_off) return;
    problem('load_fail', action: '$method ${shapeOf(path)}');
  }

  static String shapeOf(String path) {
    final clean = path.split('?').first.replaceFirst(RegExp(r'^https?://[^/]+'), '');
    final id = RegExp(r'^(\d+|[0-9a-fA-F-]{8,})$');
    return clean.split('/').map((s) => (id.hasMatch(s) && RegExp(r'\d').hasMatch(s)) || s.length > 24 ? ':id' : s).join('/');
  }

  @visibleForTesting
  void frames(List<FrameTiming> timings) {
    if (_off) return;
    // The first seconds are the app starting, not a screen stuttering.
    final t0 = _startedAt;
    if (t0 != null && _clock().difference(t0).inSeconds < 4) return;
    // A window that is minimised, covered or not the one in use draws when
    // the system lets it: that wait is not the app stuttering. On a computer
    // left open in the background every timer tick was counted as a
    // stutter (hundreds an hour on one screen nobody was looking at).
    if (!_inFront()) return;
    for (final t in timings) {
      // The app's own work on the frame (build + draw), not the time the
      // frame waited for the screen.
      frame((t.buildDuration + t.rasterDuration).inMilliseconds);
    }
  }

  void frame(int ms) {
    if (ms >= freezeMs) {
      problem('freeze', worstMs: ms);
    } else if (ms >= janksMs) {
      problem('jank', worstMs: ms);
    }
  }

  /// The same spot hit again and again in anger: the app did not answer.
  void tap(Offset at) {
    if (_off) return;
    final now = _clock();
    _taps.removeWhere((t) => now.difference(t.$1).inMilliseconds > rageWithinMs || (t.$2 - at).distance > rageRadius);
    _taps.add((now, at));
    if (_taps.length >= rageTaps) {
      _taps.clear();
      problem('rage_tap');
    }
  }

  /// What would be sent now, or null when there is nothing to say.
  Map<String, dynamic>? summary() {
    if (_screens.isEmpty && _problems.isEmpty) return null;
    return {
      'v': 2,
      'app_version': _version,
      'platform': _platform(),
      'device': _device(),
      'user': _user,
      'screens': Map<String, int>.from(_screens),
      'problems': [for (final p in _problems.values) p.json()],
    };
  }

  bool _sending = false;

  Future<void> flush() async {
    final url = _url, key = _key;
    if (_off || url == null || key == null || _sending) return;
    final body = summary();
    if (body == null) return;
    final screens = Map<String, int>.from(_screens);
    final problems = Map<String, _Problem>.from(_problems);
    _screens.clear();
    _problems.clear();
    _sending = true;
    var sent = false;
    try {
      sent = await _send(url, key, body);
    } catch (_) {
      sent = false;
    } finally {
      _sending = false;
    }
    if (sent || _off) return;
    // Not delivered (offline, server away): kept for the next window.
    screens.forEach((k, v) {
      if (_screens.length < maxScreens || _screens.containsKey(k)) _screens[k] = (_screens[k] ?? 0) + v;
    });
    problems.forEach((k, p) {
      final cur = _problems[k];
      if (cur == null) {
        if (_problems.length < maxProblems) _problems[k] = p;
      } else {
        cur.count += p.count;
        if (p.worstMs > cur.worstMs) cur.worstMs = p.worstMs;
      }
    });
  }

  static String _platform() {
    if (kIsWeb) return 'web';
    final v = Platform.operatingSystemVersion;
    final short = RegExp(r'\d+(\.\d+)?').firstMatch(v)?.group(0) ?? '';
    return '${Platform.operatingSystem} $short'.trim();
  }

  static String _device() {
    if (kIsWeb) return 'mid';
    final n = Platform.numberOfProcessors;
    return n <= 4 ? 'low' : (n <= 6 ? 'mid' : 'high');
  }

  static Future<bool> _post(String url, String key, Map<String, dynamic> summary) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.postUrl(Uri.parse(url)).timeout(const Duration(seconds: 8));
      req.headers.set('content-type', 'application/json; charset=utf-8');
      req.headers.set('x-fyona-app', key);
      req.add(utf8.encode(jsonEncode(summary)));
      final res = await req.close().timeout(const Duration(seconds: 10));
      await res.drain<void>();
      return res.statusCode == 200;
    } finally {
      client.close(force: true);
    }
  }

  @visibleForTesting
  void reset() {
    _timer?.cancel();
    _soon?.cancel();
    _timer = _soon = null;
    _url = _key = null;
    _off = false;
    _screen = '*';
    _screenAt = null;
    _screens.clear();
    _problems.clear();
    _taps.clear();
  }
}

class _Problem {
  _Problem(this.kind, this.screen, this.action, this.worstMs, this.message, this.stack, this.file, this.line, this.func);
  final String kind, screen, action;
  int worstMs;
  int count = 1;
  final String? message, stack, file, func;
  final int? line;

  Map<String, dynamic> json() => {
        'kind': kind,
        'screen': screen,
        'action': action,
        'count': count,
        if (worstMs > 0) 'worst_ms': worstMs,
        if (message != null) 'message': message,
        if (stack != null && stack!.isNotEmpty) 'stack': stack,
        if (file != null) 'file': file,
        if (line != null) 'line': line,
        if (func != null) 'func': func,
      };
}
