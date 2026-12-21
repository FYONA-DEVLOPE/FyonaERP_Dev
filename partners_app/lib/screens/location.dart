import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/glass.dart';
import '../widgets/ui.dart';

/// Countries of the world (the server's list: the admin app shows the same).
final geoCountriesProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  final d = map(await ref.watch(apiProvider).get('/partners/geo/countries'));
  return maps(d['items']);
});

/// Governorates of one country, each with its areas.
final geoRegionsProvider = FutureProvider.family<List<Map<String, dynamic>>, String>((ref, code) async {
  final d = map(await ref.watch(apiProvider).get('/partners/geo/countries/$code'));
  return maps(d['regions']);
});

/// Countries the marketers mostly come from are listed first.
const _first = ['YE', 'SA', 'SY', 'EG', 'IQ', 'JO', 'AE', 'OM', 'KW', 'QA', 'BH', 'PS', 'LB', 'LY', 'SD', 'TR', 'MA', 'DZ', 'TN'];

String geoName(Map<String, dynamic> x, bool en) => str(en ? x['en'] : x['ar'], str(x['en']));

String _fold(String s) => s
    .toLowerCase()
    .replaceAll(RegExp('[\u064B-\u0652\u0640]'), '')
    .replaceAll(RegExp('[أإآ]'), 'ا')
    .replaceAll('ة', 'ه')
    .replaceAll('ى', 'ي');

bool geoMatch(Map<String, dynamic> x, String q) {
  if (q.trim().isEmpty) return true;
  final f = _fold(q.trim());
  return _fold(str(x['ar'])).contains(f) || _fold(str(x['en'])).contains(f) || str(x['code']).toLowerCase() == f;
}

/// Where the marketer works: his country → his governorate → the areas he
/// prefers (one or MORE). [onboarding] shows it as a step of joining;
/// otherwise it edits what he chose before.
class LocationScreen extends ConsumerStatefulWidget {
  const LocationScreen({super.key, this.onboarding = false, this.header, this.onSaved});
  final bool onboarding;
  final Widget? header;
  final Future<void> Function()? onSaved;
  @override
  ConsumerState<LocationScreen> createState() => _LocationScreenState();
}

class _LocationScreenState extends ConsumerState<LocationScreen> {
  Map<String, dynamic>? _country, _region;
  final _areas = <String>{};
  final _q = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final loc = map(ref.read(sessionProvider).me['location']);
    if (loc.isNotEmpty) {
      _country = map(loc['country']);
      _region = {...map(loc['region']), 'areas': null};
      _areas.addAll([for (final a in maps(loc['areas'])) str(a['id'])]);
    }
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  int get _stage => _country == null ? 0 : (_region == null ? 1 : 2);

  void _back() {
    HapticFeedback.selectionClick();
    setState(() {
      _q.clear();
      _error = null;
      if (_region != null) {
        _region = null;
        _areas.clear();
      } else {
        _country = null;
      }
    });
  }

  Future<void> _save(List<Map<String, dynamic>> areas) async {
    if (areas.isNotEmpty && _areas.isEmpty) {
      setState(() => _error = ref.tr('geoNeedArea'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(apiProvider).put('/partners/me/location', {
        'country': str(_country!['code']),
        'region': str(_region!['id']),
        'areas': _areas.toList(),
      });
      HapticFeedback.mediumImpact();
      await ref.read(sessionProvider.notifier).reload();
      await widget.onSaved?.call();
      if (mounted && !widget.onboarding) {
        toast(context, ref.tr('saved'));
        Navigator.of(context).maybePop();
      }
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    final en = ref.isEn;
    final stage = _stage;
    final (HIcon icon, String title, String hint) = switch (stage) {
      0 => (HugeIcons.strokeRoundedGlobe02, ref.tr('geoCountryTitle'), ref.tr('geoCountryHint')),
      1 => (HugeIcons.strokeRoundedMapsLocation01, ref.tr('geoRegionTitle'), ref.tr('geoRegionHint')),
      _ => (HugeIcons.strokeRoundedLocation05, ref.tr('geoAreasTitle'), ref.tr('geoAreasHint')),
    };
    return PopScope(
      // Editing: back leaves the page (the chips above go a level up).
      canPop: stage == 0 || !widget.onboarding,
      onPopInvokedWithResult: (did, _) {
        if (!did && !_busy) _back();
      },
      child: Scaffold(
        appBar: widget.onboarding ? null : AppBar(title: Text(ref.tr('geoMine')), backgroundColor: Colors.transparent),
        extendBodyBehindAppBar: true,
        body: GlassBackdrop(
          child: SafeArea(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (widget.header != null) ...[widget.header!, const SizedBox(height: 18)],
                  Row(children: [
                    GlassIcon(icon),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900, height: 1.3)),
                        Text(hint, style: TextStyle(color: p.text2, fontSize: 12.5, height: 1.5)),
                      ]),
                    ),
                  ]),
                  if (stage > 0) ...[
                    const SizedBox(height: 12),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      _Crumb(
                        key: const ValueKey('geo-crumb-country'),
                        leading: FlagBox(str(_country!['code']), size: 18),
                        label: geoName(_country!, en),
                        onTap: _busy
                            ? null
                            : () => setState(() {
                                  _country = null;
                                  _region = null;
                                  _areas.clear();
                                  _q.clear();
                                }),
                      ),
                      if (stage == 2)
                        _Crumb(
                          key: const ValueKey('geo-crumb-region'),
                          leading: const Ic(HugeIcons.strokeRoundedMapsLocation01, size: 16, color: Fy.primary),
                          label: geoName(_region!, en),
                          onTap: _busy
                              ? null
                              : () => setState(() {
                                    _region = null;
                                    _areas.clear();
                                    _q.clear();
                                  }),
                        ),
                    ]),
                  ],
                  const SizedBox(height: 12),
                  Glass(
                    padding: EdgeInsets.zero,
                    radius: 16,
                    child: TextField(
                      key: const ValueKey('geo-search'),
                      controller: _q,
                      onChanged: (_) => setState(() {}),
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: ref.tr('geoSearch'),
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        prefixIcon: Padding(padding: const EdgeInsets.all(12), child: Ic(HugeIcons.strokeRoundedSearch01, size: 20, color: p.text2)),
                        suffixIcon: _q.text.isEmpty
                            ? null
                            : IconButton(icon: Icon(Icons.close_rounded, size: 19, color: p.text2), onPressed: () => setState(_q.clear)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ]),
              ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: KeyedSubtree(key: ValueKey('stage-$stage-${str(_country?['code'])}-${str(_region?['id'])}'), child: _body(stage, en)),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _wait(AsyncValue<List<Map<String, dynamic>>> v, Widget Function(List<Map<String, dynamic>>) data, VoidCallback retry) => v.when(
        loading: () => const Loading(),
        error: (e, _) => ListView(children: [ErrorView(e is ApiError ? e.message : '$e', onRetry: retry, retryLabel: ref.tr('retry'))]),
        data: data,
      );

  Widget _body(int stage, bool en) {
    if (stage == 0) {
      return _wait(ref.watch(geoCountriesProvider), (all) {
        final items = [for (final c in all) if (geoMatch(c, _q.text)) c]
          ..sort((a, b) {
            final ia = _first.indexOf(str(a['code'])), ib = _first.indexOf(str(b['code']));
            if (ia != ib) return (ia < 0 ? 999 : ia).compareTo(ib < 0 ? 999 : ib);
            return geoName(a, en).compareTo(geoName(b, en));
          });
        return _list(items, (c) => _Row(
              key: ValueKey('geo-country-${str(c['code'])}'),
              leading: FlagBox(str(c['code'])),
              title: geoName(c, en),
              onTap: () => setState(() {
                _country = c;
                _q.clear();
              }),
            ));
      }, () => ref.invalidate(geoCountriesProvider));
    }
    final code = str(_country!['code']);
    return _wait(ref.watch(geoRegionsProvider(code)), (regions) {
      if (stage == 1) {
        final items = [for (final r in regions) if (geoMatch(r, _q.text)) r]..sort((a, b) => geoName(a, en).compareTo(geoName(b, en)));
        return _list(items, (r) => _Row(
              key: ValueKey('geo-region-${str(r['id'])}'),
              leading: const GlassIcon(HugeIcons.strokeRoundedMapsLocation01, size: 36),
              title: geoName(r, en),
              trailing: maps(r['areas']).isEmpty ? null : ref.tr('geoAreasCount', {'n': '${maps(r['areas']).length}'}),
              onTap: () => setState(() {
                _region = r;
                _areas.clear();
                _q.clear();
              }),
            ));
      }
      final region = regions.firstWhere((r) => str(r['id']) == str(_region!['id']), orElse: () => const {});
      final all = maps(region['areas'])..sort((a, b) => geoName(a, en).compareTo(geoName(b, en)));
      final items = [for (final a in all) if (geoMatch(a, _q.text)) a];
      return Column(children: [
        // Owner 21-12b: «أهم شيء وضّح للمسوق أنه يقدر يختار أكثر من منطقة».
        if (all.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Glass(
              key: const ValueKey('geo-multi-hint'),
              tint: Fy.primary,
              radius: 16,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Row(children: [
                const Ic(HugeIcons.strokeRoundedTaskDone01, color: Fy.primary, size: 22),
                const SizedBox(width: 10),
                Expanded(child: Text(ref.tr('geoMulti'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, height: 1.5))),
              ]),
            ),
          ),
        Expanded(
          child: all.isEmpty
              ? ListView(children: [Empty(ref.tr('geoNoAreas'), icon: HugeIcons.strokeRoundedLocation05)])
              : _list(items, (a) {
                  final on = _areas.contains(str(a['id']));
                  return _Row(
                    key: ValueKey('geo-area-${str(a['id'])}'),
                    selected: on,
                    leading: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: on ? Fy.primary : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: on ? Fy.primary : context.fy.text3, width: 1.6),
                      ),
                      child: on ? const Icon(Icons.check_rounded, size: 18, color: Colors.white) : null,
                    ),
                    title: geoName(a, en),
                    onTap: () => setState(() {
                      on ? _areas.remove(str(a['id'])) : _areas.add(str(a['id']));
                      _error = null;
                    }),
                  );
                }),
        ),
        _SaveBar(
          count: _areas.length,
          error: _error,
          busy: _busy,
          label: widget.onboarding ? ref.tr('geoNextAgreement') : ref.tr('save'),
          countLabel: all.isEmpty ? '' : ref.tr('geoChosen', {'n': '${_areas.length}'}),
          onSave: () => _save(all),
        ),
      ]);
    }, () => ref.invalidate(geoRegionsProvider(code)));
  }

  Widget _list(List<Map<String, dynamic>> items, Widget Function(Map<String, dynamic>) row) => items.isEmpty
      ? ListView(children: [Empty(ref.tr('geoNothing'), icon: HugeIcons.strokeRoundedSearch01)])
      : ListView.separated(
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 20),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (_, i) => row(items[i]),
        );
}

class _Row extends StatelessWidget {
  const _Row({super.key, required this.leading, required this.title, required this.onTap, this.trailing, this.selected = false});
  final Widget leading;
  final String title;
  final String? trailing;
  final VoidCallback onTap;
  final bool selected;
  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    return Glass(
      onTap: onTap,
      selected: selected,
      radius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(children: [
        leading,
        const SizedBox(width: 12),
        Expanded(child: Text(title, style: TextStyle(fontWeight: selected ? FontWeight.w900 : FontWeight.w700, fontSize: 15, height: 1.4))),
        if (trailing != null) Text(trailing!, style: TextStyle(color: p.text3, fontSize: 11.5, fontWeight: FontWeight.w700)),
      ]),
    );
  }
}

class _Crumb extends StatelessWidget {
  const _Crumb({super.key, required this.leading, required this.label, this.onTap});
  final Widget leading;
  final String label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Glass(
        onTap: onTap,
        radius: 99,
        padding: const EdgeInsetsDirectional.fromSTEB(10, 6, 8, 6),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          leading,
          const SizedBox(width: 6),
          Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13))),
          const SizedBox(width: 6),
          Icon(Icons.edit_rounded, size: 14, color: context.fy.text3),
        ]),
      );
}

class _SaveBar extends StatelessWidget {
  const _SaveBar({required this.count, required this.error, required this.busy, required this.label, required this.countLabel, required this.onSave});
  final int count;
  final String? error;
  final bool busy;
  final String label, countLabel;
  final VoidCallback onSave;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (error != null)
            Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(error!, style: const TextStyle(color: Fy.danger, fontWeight: FontWeight.w700))),
          if (countLabel.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(countLabel, key: const ValueKey('geo-count'), style: TextStyle(color: count > 0 ? Fy.success : context.fy.text2, fontWeight: FontWeight.w800, fontSize: 13)),
            ),
          Btn(label, key: const ValueKey('geo-save'), icon: HugeIcons.strokeRoundedTick02, busy: busy, onPressed: onSave),
        ]),
      );
}

/// His place in one tidy card (settings, home).
class LocationSummary extends ConsumerWidget {
  const LocationSummary({super.key, required this.location, this.onTap});
  final Map<String, dynamic> location;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final en = ref.isEn;
    final country = map(location['country']);
    final areas = maps(location['areas']);
    return Box(
      onTap: onTap,
      child: Row(children: [
        FlagBox(str(country['code']), size: 30),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${geoName(country, en)} · ${geoName(map(location['region']), en)}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5)),
            if (areas.isNotEmpty)
              Text([for (final a in areas) geoName(a, en)].join(en ? ', ' : '، '),
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.fy.text2, fontSize: 12.5, height: 1.5)),
          ]),
        ),
        if (onTap != null) Ic(HugeIcons.strokeRoundedEdit02, size: 18, color: context.fy.text3),
      ]),
    );
  }
}
