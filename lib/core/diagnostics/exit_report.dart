import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../experience/experience_monitor.dart';

/// After the app froze (ANR) or crashed, the next launch hands the system's
/// report to the monitoring centre by itself (owner 24-12-2026: the user is
/// never asked and never sees a report window — the team sees the problem in
/// the admin app, already classified, and fixes it).
///
/// What leaves the phone is the short form only: what the system says
/// happened and the first frames of the app's own code (addresses and the
/// build id, which the team turns into file and line). No user data.
abstract final class ExitReport {
  static const _channel = MethodChannel('com.fyona.erp/diagnostics');

  static Future<void> sendSilently() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      final report = await _channel.invokeMethod<String>('lastExit');
      if (report == null || report.isEmpty) return;
      for (final exit in digest(report)) {
        ExperienceMonitor.I.problem(exit.frozen ? 'freeze' : 'crash',
            screen: '*', action: 'exit', worstMs: exit.waitedMs,
            message: exit.message, stack: exit.stack);
      }
      // The address of the monitoring centre comes with the update check.
      for (var i = 0; i < 24 && !ExperienceMonitor.I.configured; i++) {
        await Future<void>.delayed(const Duration(seconds: 5));
      }
      await ExperienceMonitor.I.flush();
    } catch (_) {}
  }

  /// Each exit of the report, shortened.
  @visibleForTesting
  static List<({bool frozen, int waitedMs, String message, String stack})> digest(String report) {
    final head = report.split('\n=== ').first.split('\n').where((l) => l.startsWith('device=') || l.startsWith('app=')).join(' ');
    final out = <({bool frozen, int waitedMs, String message, String stack})>[];
    for (final part in report.split('\n=== ').skip(1).take(3)) {
      final lines = part.split('\n');
      final kind = lines.first.split(' ').first;
      final description = lines.firstWhere((l) => l.startsWith('description='), orElse: () => '').replaceFirst('description=', '');
      final waited = int.tryParse(RegExp(r'Waited (\d+)ms').firstMatch(description)?.group(1) ?? '') ?? 0;
      // The app's own frames, each address once, as far as the first
      // thread goes (the "main" thread is first).
      final frames = <String>[];
      String? build;
      for (final l in lines) {
        if (l.startsWith('"') && frames.isNotEmpty) break;
        final m = RegExp(r'#\d+ pc ([0-9a-f]+)\s+\S*/(lib\w+\.so)(?:.*BuildId: ([0-9a-f]+))?').firstMatch(l);
        if (m == null) continue;
        if (m[2] == 'libapp.so') build ??= m[3];
        final f = '${m[2]} ${m[1]}';
        if (!frames.contains(f)) frames.add(f);
        if (frames.length >= 40) break;
      }
      out.add((
        frozen: kind == 'ANR',
        waitedMs: waited,
        message: '$kind $head ${description.length > 300 ? description.substring(0, 300) : description}'.trim(),
        stack: ['build=${build ?? '?'}', ...frames].join('\n'),
      ));
    }
    return out;
  }
}
