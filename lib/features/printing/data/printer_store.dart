import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../branches/data/branch_scope.dart';
import '../domain/printer_models.dart';

/// The printers of each branch and the default printer of each branch.
///
/// Kept on this device only (a printer is a physical thing next to this
/// phone / PC). Every branch has its OWN printers (owner, 01-12: a printer
/// added in one branch never shows in another) and remembers its default
/// printer, paper, copies and cut — opening a branch picks its printer.
class PrinterStore {
  PrinterStore({String Function()? scope}) : _scope = scope ?? currentScope;

  final String Function() _scope;

  /// Before 01-12: one list for the whole device (every branch saw it).
  static const _kSavedShared = 'print_saved_printers_v2';
  static String _kSaved(String scope) => 'print_saved_printers_v3:$scope';
  static String _kDefault(String scope) => 'print_default_v2:$scope';

  /// The settings last used on this device, whatever the branch (owner
  /// 14-12: «the settings stay as I last printed until I change them»): a
  /// branch that has none of its own yet starts from them. The printer
  /// itself stays per branch.
  static const _kLastUsed = 'print_last_settings_v1';
  static String _kUser(String scope) => 'print_user_defaults_v1:$scope';

  // Older single-printer keys (one printer for the whole device).
  static const _kOldPrinter = 'biz_print_printer';
  static const _kOldPaper = 'biz_print_paper';
  static const _kOldCopies = 'biz_print_copies';
  static const _kOldAutoCut = 'biz_print_autocut';

  /// `<organization>/<branch>` (or `all`), falling back to `device`.
  static String currentScope() {
    final org = BranchScope.organizationId ?? '';
    if (BranchScope.allMode) return '$org/all';
    final branch = BranchScope.branchId ?? '';
    return org.isEmpty && branch.isEmpty ? 'device' : '$org/$branch';
  }

  static List<PrinterDevice> _decode(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      return [
        for (final e in (jsonDecode(raw) as List).whereType<Map>())
          PrinterDevice.fromJson(Map<String, dynamic>.from(e)),
      ];
    } catch (_) {
      return [];
    }
  }

  /// This branch's printers. The first time a branch opens after the
  /// split, it keeps only the old shared printer it had chosen as its own
  /// default — the others stay with the branch that chose them.
  Future<List<PrinterDevice>> saved() async {
    final p = await SharedPreferences.getInstance();
    final key = _kSaved(_scope());
    final raw = p.getString(key);
    if (raw != null) return _decode(raw);
    final mine = (await load()).printer;
    final list = [
      if (mine != null)
        _decode(p.getString(_kSavedShared)).firstWhere((x) => x.id == mine.id, orElse: () => mine),
    ];
    await p.setString(key, jsonEncode([for (final x in list) x.toJson()]));
    return list;
  }

  Future<void> remember(PrinterDevice d) async {
    final list = await saved();
    list.removeWhere((x) => x.id == d.id);
    list.insert(0, d);
    final p = await SharedPreferences.getInstance();
    await p.setString(
        _kSaved(_scope()), jsonEncode([for (final x in list.take(20)) x.toJson()]));
  }

  Future<void> forget(String id) async {
    final list = await saved()..removeWhere((x) => x.id == id);
    final p = await SharedPreferences.getInstance();
    await p.setString(_kSaved(_scope()), jsonEncode([for (final x in list) x.toJson()]));
    final prefs = await load();
    if (prefs.printer?.id == id) await save(prefs.copyWith(clearPrinter: true));
  }

  /// Preferences of the current branch (migrates the old device-wide ones
  /// the first time).
  Future<PrintPrefs> load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_kDefault(_scope()));
    if (raw != null && raw.isNotEmpty) {
      try {
        final j = Map<String, dynamic>.from(jsonDecode(raw) as Map);
        return PrintPrefs(
          printer: j['printer'] is Map
              ? PrinterDevice.fromJson(Map<String, dynamic>.from(j['printer'] as Map))
              : null,
          paper: PrintPaper.values.firstWhere((x) => x.name == j['paper'],
              orElse: () => PrintPaper.thermal80),
          copies: (j['copies'] as num?)?.toInt().clamp(1, 999) ?? 1,
          autoCut: j['autoCut'] != false,
          color: j['color'] != false,
        );
      } catch (_) {}
    }
    final last = p.getString(_kLastUsed);
    if (last != null && last.isNotEmpty) {
      try {
        final j = Map<String, dynamic>.from(jsonDecode(last) as Map);
        return PrintPrefs(
          printer: _legacy(p).printer,
          paper: PrintPaper.values.firstWhere((x) => x.name == j['paper'],
              orElse: () => PrintPaper.thermal80),
          copies: (j['copies'] as num?)?.toInt().clamp(1, 999) ?? 1,
          autoCut: j['autoCut'] != false,
          color: j['color'] != false,
        );
      } catch (_) {}
    }
    return _legacy(p);
  }

  Future<void> save(PrintPrefs prefs) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
        _kDefault(_scope()),
        jsonEncode({
          if (prefs.printer != null) 'printer': prefs.printer!.toJson(),
          'paper': prefs.paper.name,
          'copies': prefs.copies,
          'autoCut': prefs.autoCut,
          'color': prefs.color,
        }));
    await p.setString(
        _kLastUsed,
        jsonEncode({
          'paper': prefs.paper.name,
          'copies': prefs.copies,
          'autoCut': prefs.autoCut,
          'color': prefs.color,
        }));
    if (prefs.printer != null) await remember(prefs.printer!);
  }

  static Map<String, dynamic> _json(PrintPrefs prefs) => {
        if (prefs.printer != null) 'printer': prefs.printer!.toJson(),
        'paper': prefs.paper.name,
        'copies': prefs.copies,
        'autoCut': prefs.autoCut,
        'color': prefs.color,
      };

  /// The default settings: the user's own when he saved them, otherwise
  /// the settings of the last print.
  Future<PrintDefaults> defaults() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_kUser(_scope()));
    var direct = true;
    if (raw != null && raw.isNotEmpty) {
      try {
        final j = Map<String, dynamic>.from(jsonDecode(raw) as Map);
        direct = j['direct'] != false;
        if (j['byUser'] == true) {
          return PrintDefaults(
            direct: direct,
            byUser: true,
            prefs: PrintPrefs(
              printer: j['printer'] is Map ? PrinterDevice.fromJson(Map<String, dynamic>.from(j['printer'] as Map)) : null,
              paper: PrintPaper.values.firstWhere((x) => x.name == j['paper'], orElse: () => PrintPaper.thermal80),
              copies: (j['copies'] as num?)?.toInt().clamp(1, 999) ?? 1,
              autoCut: j['autoCut'] != false,
              color: j['color'] != false,
            ),
          );
        }
      } catch (_) {}
    }
    return PrintDefaults(prefs: await load(), direct: direct);
  }

  /// [byUser] false keeps only the direct switch: the settings go back to
  /// following the last print.
  Future<void> saveDefaults(PrintDefaults d) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kUser(_scope()), jsonEncode({'direct': d.direct, 'byUser': d.byUser, if (d.byUser) ..._json(d.prefs)}));
    if (d.byUser && d.prefs.printer != null) await remember(d.prefs.printer!);
  }

  PrintPrefs _legacy(SharedPreferences p) {
    PrinterDevice? printer;
    final raw = p.getString(_kOldPrinter);
    if (raw != null && raw.isNotEmpty) {
      final m = <String, dynamic>{};
      for (final part in raw.split('&')) {
        final i = part.indexOf('=');
        if (i > 0) m[part.substring(0, i)] = part.substring(i + 1);
      }
      try {
        printer = PrinterDevice.fromJson(m);
      } catch (_) {}
    }
    return PrintPrefs(
      printer: printer,
      paper: PrintPaper.values.firstWhere((x) => x.name == p.getString(_kOldPaper),
          orElse: () => PrintPaper.thermal80),
      copies: p.getInt(_kOldCopies) ?? 1,
      autoCut: p.getBool(_kOldAutoCut) ?? true,
    );
  }
}
