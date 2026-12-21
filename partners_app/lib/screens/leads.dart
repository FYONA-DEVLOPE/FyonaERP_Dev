import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/push.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/fyona_refresh.dart';
import '../widgets/glass.dart';
import '../widgets/ui.dart';
import 'location.dart';

/// «طلبات التفعيل» (owner 21-12b): merchants the administration sent to this
/// marketer, and the ones he passed to another marketer («منقول»).
final leadsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final d = map(await ref.watch(apiProvider).get('/partners/leads'));
  return maps(d['items']);
});

(Color, HIcon) leadLook(String status) => switch (status) {
      'new' => (Fy.primary, HugeIcons.strokeRoundedLocation05),
      'in_progress' => (Fy.warning, HugeIcons.strokeRoundedClock01),
      'done' => (Fy.success, HugeIcons.strokeRoundedCheckmarkCircle02),
      'failed' => (Fy.danger, HugeIcons.strokeRoundedCancelCircle),
      'transferred' => (Fy.info, HugeIcons.strokeRoundedArrowDataTransferHorizontal),
      _ => (Fy.info, HugeIcons.strokeRoundedNote01),
    };

String leadStatusKey(Map<String, dynamic> l) =>
    str(l['status']) == 'new' && l['transferred_to_me'] == true ? 'leadToMe' : 'lead_${str(l['status'])}';

class LeadsScreen extends ConsumerWidget {
  const LeadsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A new or transferred request refreshes the list by itself.
    ref.listen(pushTickProvider, (_, _) => ref.invalidate(leadsProvider));
    final v = ref.watch(leadsProvider);
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: Text(ref.tr('leads')), backgroundColor: Colors.transparent),
      body: GlassBackdrop(
        child: SafeArea(
          child: FyonaRefresh(
            color: Fy.primary,
            onRefresh: () async {
              ref.invalidate(leadsProvider);
              await ref.read(sessionProvider.notifier).reload();
            },
            child: v.when(
              skipLoadingOnRefresh: true,
              loading: () => ListView(children: const [Loading()]),
              error: (e, _) => ListView(children: [ErrorView(e is ApiError ? e.message : '$e', onRetry: () => ref.invalidate(leadsProvider), retryLabel: ref.tr('retry'))]),
              data: (items) => items.isEmpty
                  ? ListView(children: [Empty(ref.tr('leadsEmpty'), icon: HugeIcons.strokeRoundedLocation05)])
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(18, 8, 18, 30),
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (_, i) => LeadTile(lead: items[i]),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class LeadTile extends ConsumerWidget {
  const LeadTile({super.key, required this.lead});
  final Map<String, dynamic> lead;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.fy;
    final en = ref.isEn;
    final (color, icon) = leadLook(str(lead['status']));
    return Glass(
      key: ValueKey('lead-${str(lead['ref_no'])}'),
      onTap: () => openLead(context, ref, lead),
      child: Row(children: [
        GlassIcon(icon, color: color),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(str(lead['merchant_name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
            const SizedBox(height: 2),
            Text(str(en ? lead['address_en'] : lead['address_ar']), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.text2, fontSize: 12.5)),
            const SizedBox(height: 6),
            Row(children: [
              Chip2(ref.tr(leadStatusKey(lead)), color: color),
              const Spacer(),
              Text(fmtDate(date(lead['created_at']), en ? 'en' : 'ar'), style: TextStyle(color: p.text3, fontSize: 11.5)),
            ]),
          ]),
        ),
      ]),
    );
  }
}

/// Opens one request (by its row, or by its id from a tapped notification).
Future<void> openLead(BuildContext context, WidgetRef ref, Map<String, dynamic> lead) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => LeadScreen(lead: lead)));

class LeadScreen extends ConsumerStatefulWidget {
  const LeadScreen({super.key, required this.lead});
  final Map<String, dynamic> lead;
  @override
  ConsumerState<LeadScreen> createState() => _LeadScreenState();
}

class _LeadScreenState extends ConsumerState<LeadScreen> {
  late Map<String, dynamic> _l = widget.lead;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (!_l.containsKey('merchant_name')) _reload();
  }

  Future<void> _reload() async {
    try {
      final l = map(await ref.read(apiProvider).get('/partners/leads/${str(_l['id'], str(_l['lead_id']))}'));
      if (mounted && l.isNotEmpty) setState(() => _l = l);
    } catch (_) {}
  }

  Future<void> _act(Future<dynamic> Function(Api api, String id) call, {String? done}) async {
    setState(() => _busy = true);
    try {
      final l = map(await call(ref.read(apiProvider), str(_l['id'])));
      HapticFeedback.mediumImpact();
      ref.invalidate(leadsProvider);
      ref.read(sessionProvider.notifier).reload().ignore();
      if (!mounted) return;
      setState(() => _l = l);
      if (done != null) toast(context, done);
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _failed() async {
    final reason = await _askReason(context, ref, title: ref.tr('leadFailTitle'), hint: ref.tr('leadFailHint'), ok: ref.tr('leadFailSend'));
    if (reason == null) return;
    await _act((api, id) => api.post('/partners/leads/$id/status', {'status': 'failed', 'reason': reason}), done: ref.tr('leadFailSent'));
  }

  /// «رفض»: the marketers of the same area appear at once; he picks one.
  Future<void> _transfer() async {
    setState(() => _busy = true);
    List<Map<String, dynamic>> people;
    try {
      people = maps(map(await ref.read(apiProvider).get('/partners/leads/${str(_l['id'])}/candidates'))['items']);
    } on ApiError catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        toast(context, e.message, error: true);
      }
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    final en = ref.isEn;
    if (people.isEmpty) {
      final go = await ask(context, ref.tr('leadNoOne'), ref.tr('leadNoOneBody'), ok: ref.tr('leadReturn'), cancel: ref.tr('cancel'), danger: true);
      if (go) await _act((api, id) => api.post('/partners/leads/$id/return', const {}), done: ref.tr('leadReturned'));
      return;
    }
    final to = await sheet<Map<String, dynamic>>(context, title: ref.tr('leadPick'), builder: (c) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(ref.tr('leadPickHint'), textAlign: TextAlign.center, style: TextStyle(color: c.fy.text2, height: 1.6, fontSize: 13)),
        const SizedBox(height: 12),
        for (final m in people)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Box(
              key: ValueKey('lead-to-${str(m['id'])}'),
              onTap: () => Navigator.pop(c, m),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Row(children: [
                const GlassIcon(HugeIcons.strokeRoundedUserSwitch, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(str(m['full_name']), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5)),
                    Text(str(m['phone']), textDirection: TextDirection.ltr, style: TextStyle(color: c.fy.text2, fontSize: 12.5)),
                    Text([for (final a in maps(map(m['location'])['areas'])) geoName(a, en)].join(en ? ', ' : '، '),
                        maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: c.fy.text3, fontSize: 11.5, height: 1.5)),
                  ]),
                ),
                Chip2(ref.tr(m['same_area'] == true ? 'leadSameArea' : 'leadSameRegion'), color: m['same_area'] == true ? Fy.success : Fy.info),
              ]),
            ),
          ),
      ]);
    });
    if (to == null || !mounted) return;
    if (!await ask(context, ref.tr('leadTransferAsk'), ref.tr('leadTransferBody', {'name': str(to['full_name'])}), ok: ref.tr('leadTransferOk'), cancel: ref.tr('cancel'))) return;
    await _act((api, id) => api.post('/partners/leads/$id/transfer', {'to': str(to['id'])}), done: ref.tr('leadTransferred'));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    final en = ref.isEn;
    final l = _l;
    final status = str(l['status']);
    final (color, icon) = leadLook(status);
    final from = map(l['from_partner']);
    final to = map(l['to_partner']);
    final phone = str(l['merchant_phone']);
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: Text(str(l['ref_no'], ref.tr('leads')), textDirection: TextDirection.ltr), backgroundColor: Colors.transparent),
      body: GlassBackdrop(
        child: SafeArea(
          child: !l.containsKey('merchant_name')
              ? const Loading()
              : ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 26), children: [
                  Glass(
                    tint: color,
                    child: Row(children: [
                      GlassIcon(icon, color: color, size: 50),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(ref.tr(leadStatusKey(l)), key: const ValueKey('lead-status'), style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: color)),
                          Text(ref.tr('leadHint_$status'), style: TextStyle(color: p.text2, fontSize: 12.5, height: 1.5)),
                        ]),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  Glass(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text(ref.tr('leadMerchant'), style: TextStyle(color: p.text2, fontWeight: FontWeight.w800, fontSize: 12.5)),
                      const SizedBox(height: 6),
                      KV(ref.tr('leadName'), str(l['merchant_name']), strong: true),
                      KV(ref.tr('leadPhone'), phone, ltr: true),
                      KV(ref.tr('leadAddress'), str(en ? l['address_en'] : l['address_ar'])),
                      if (str(l['address_note']).isNotEmpty) KV(ref.tr('leadAddressNote'), str(l['address_note'])),
                      if (str(l['system']).isNotEmpty) KV(ref.tr('leadSystem'), str(en ? l['system_en'] : l['system_ar'])),
                      KV(ref.tr('leadDate'), fmtDateTime(date(l['created_at']), en ? 'en' : 'ar')),
                      if (status == 'failed' && str(l['fail_reason']).isNotEmpty) KV(ref.tr('leadFailReason'), str(l['fail_reason']), color: Fy.danger),
                      const SizedBox(height: 6),
                      Btn(ref.tr('leadCopyPhone'), kind: BtnKind.ghost, icon: HugeIcons.strokeRoundedCall02, onPressed: () {
                        Clipboard.setData(ClipboardData(text: phone));
                        toast(context, ref.tr('copied'));
                      }),
                    ]),
                  ),
                  if (status == 'transferred' && to.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _Person(title: ref.tr('leadMovedTo'), m: to),
                  ],
                  const SizedBox(height: 16),
                  if (status == 'new') ...[
                    Btn(ref.tr('leadAccept'), key: const ValueKey('lead-accept'), icon: HugeIcons.strokeRoundedTick02, busy: _busy,
                        onPressed: () => _act((api, id) => api.post('/partners/leads/$id/accept'), done: ref.tr('leadAccepted'))),
                    const SizedBox(height: 10),
                    Btn(ref.tr('leadReject'), key: const ValueKey('lead-reject'), kind: BtnKind.danger, icon: HugeIcons.strokeRoundedUserSwitch, onPressed: _busy ? null : _transfer),
                  ] else if (status == 'in_progress') ...[
                    Btn(ref.tr('leadDone'), key: const ValueKey('lead-done'), icon: HugeIcons.strokeRoundedCheckmarkCircle02, busy: _busy, onPressed: () async {
                      if (!await ask(context, ref.tr('leadDoneAsk'), ref.tr('leadDoneBody'), ok: ref.tr('leadDone'), cancel: ref.tr('cancel'))) return;
                      await _act((api, id) => api.post('/partners/leads/$id/status', {'status': 'done'}), done: ref.tr('leadDoneSaved'));
                    }),
                    const SizedBox(height: 10),
                    Btn(ref.tr('leadFail'), key: const ValueKey('lead-fail'), kind: BtnKind.danger, icon: HugeIcons.strokeRoundedCancelCircle, onPressed: _busy ? null : _failed),
                    const SizedBox(height: 10),
                    Btn(ref.tr('leadPass'), key: const ValueKey('lead-pass'), kind: BtnKind.ghost, icon: HugeIcons.strokeRoundedUserSwitch, onPressed: _busy ? null : _transfer),
                  ],
                  // Last on the page: who passed it to him (owner 21-12b).
                  if (l['transferred_to_me'] == true && from.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    _Person(key: const ValueKey('lead-from'), title: ref.tr('leadMovedFrom'), m: from),
                  ],
                ]),
        ),
      ),
    );
  }
}

class _Person extends ConsumerWidget {
  const _Person({super.key, required this.title, required this.m});
  final String title;
  final Map<String, dynamic> m;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Glass(
        tint: Fy.info,
        child: Row(children: [
          const GlassIcon(HugeIcons.strokeRoundedArrowDataTransferHorizontal, color: Fy.info),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: TextStyle(color: context.fy.text2, fontSize: 12.5, fontWeight: FontWeight.w800)),
              Text(str(m['full_name']), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
              Text(str(m['phone']), textDirection: TextDirection.ltr, style: TextStyle(color: context.fy.text2, fontSize: 13)),
            ]),
          ),
          IconButton(
            tooltip: ref.tr('copy'),
            icon: Ic(HugeIcons.strokeRoundedCopy01, color: context.fy.text),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: str(m['phone'])));
              toast(context, ref.tr('copied'));
            },
          ),
        ]),
      );
}

Future<String?> _askReason(BuildContext context, WidgetRef ref, {required String title, required String hint, required String ok}) {
  final c = TextEditingController();
  String? err;
  return sheet<String>(context, title: title, builder: (ctx) {
    return StatefulBuilder(builder: (ctx, set) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(hint, style: TextStyle(color: ctx.fy.text2, height: 1.6)),
        const SizedBox(height: 12),
        TextField(key: const ValueKey('lead-reason'), controller: c, autofocus: true, minLines: 3, maxLines: 6, maxLength: 600,
            decoration: InputDecoration(hintText: ref.tr('leadFailField'), errorText: err)),
        const SizedBox(height: 10),
        Btn(ok, key: const ValueKey('lead-reason-send'), kind: BtnKind.danger, onPressed: () {
          if (c.text.trim().length < 3) return set(() => err = ref.tr('leadFailNeed'));
          Navigator.pop(ctx, c.text.trim());
        }),
      ]);
    });
  });
}

/// The home screen's «طلبات التفعيل» button, with what waits for him.
class LeadsButton extends ConsumerWidget {
  const LeadsButton({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = map(ref.watch(sessionProvider).me['leads']);
    final fresh = num0(c['new']).toInt(), running = num0(c['in_progress']).toInt();
    final p = context.fy;
    return Box(
      key: const ValueKey('home-leads'),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LeadsScreen())),
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      child: Row(children: [
        const GlassIcon(HugeIcons.strokeRoundedLocation05, size: 46),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(ref.tr('leads'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15.5)),
            Text(
              fresh > 0
                  ? ref.tr('leadsNew', {'n': '$fresh'})
                  : (running > 0 ? ref.tr('leadsRunning', {'n': '$running'}) : ref.tr('leadsHint')),
              style: TextStyle(color: fresh > 0 ? Fy.primary : p.text2, fontSize: 12.5, fontWeight: fresh > 0 ? FontWeight.w800 : FontWeight.w600),
            ),
          ]),
        ),
        if (fresh > 0)
          Container(
            constraints: const BoxConstraints(minWidth: 26),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: Fy.danger, borderRadius: BorderRadius.circular(99)),
            child: Text('$fresh', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13)),
          ),
        const SizedBox(width: 4),
        Icon(Directionality.of(context) == TextDirection.rtl ? Icons.chevron_left_rounded : Icons.chevron_right_rounded, color: p.text3),
      ]),
    );
  }
}
