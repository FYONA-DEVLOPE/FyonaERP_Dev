import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:printing/printing.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../core/api.dart';
import '../core/config.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/push.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/fyona_refresh.dart';
import '../widgets/glass.dart';
import '../widgets/ui.dart';
import 'centre_chat.dart';
import 'centre_templates.dart';

export 'centre_chat.dart' show PostScreen;

/// «مركز الإدارة والمراقبة» (owner 24-12c): what the administration publishes
/// to every marketer — marketing plans, promotions, events, news, workshops
/// and announcements — each with its details, files and a discussion.

/// The posts of one kind ('' = all of them).
final centreProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, kind) async {
  return map(await ref.watch(apiProvider).get('/partners/centre', query: {if (kind.isNotEmpty) 'kind': kind}));
});

final centrePostProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, id) async {
  return map(await ref.watch(apiProvider).get('/partners/centre/posts/$id'));
});

/// A picture of a post (kept while the app is open: lists scroll smoothly).
final centreImageProvider = FutureProvider.family<Uint8List, (String, String)>((ref, k) async {
  return Uint8List.fromList(await ref.watch(apiProvider).bytes('/partners/centre/posts/${k.$1}/files/${k.$2}'));
});

/// The picture a post opens with.
Map<String, dynamic>? coverOf(Map<String, dynamic> post) => maps(post['files']).where((f) => str(f['kind']) == 'image').firstOrNull;

(Color, HIcon) centreLook(String kind) => switch (kind) {
      'room' => (const Color(0xFF0F766E), HugeIcons.strokeRoundedBubbleChat),
      'plan' => (Fy.primary, HugeIcons.strokeRoundedTask01),
      'promotion' => (const Color(0xFFDB2777), HugeIcons.strokeRoundedGift),
      'event' => (const Color(0xFF7C3AED), HugeIcons.strokeRoundedCalendar03),
      'workshop' => (const Color(0xFF0891B2), HugeIcons.strokeRoundedMortarboard01),
      'news' => (Fy.info, HugeIcons.strokeRoundedNews),
      _ => (Fy.warning, HugeIcons.strokeRoundedMegaphone01),
    };

/// Long texts shrink by themselves (owner 24-12c): the longer the text, the
/// smaller its letters, down to a size that still reads well.
double fitText(String text, double base, {double min = 12.5, int from = 40, int to = 400}) {
  final n = text.characters.length;
  if (n <= from) return base;
  if (n >= to) return min;
  return base - (base - min) * (n - from) / (to - from);
}

String fileSize(int bytes) => bytes >= 1024 * 1024 ? '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB' : '${(bytes / 1024).ceil()} KB';

/// The home screen's button, with what is new since his last visit.
class CentreButton extends ConsumerWidget {
  const CentreButton({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fresh = num0(ref.watch(sessionProvider).me['centre_unread']).toInt();
    final p = context.fy;
    return Box(
      key: const ValueKey('home-centre'),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CentreScreen())),
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      child: Row(children: [
        const GlassIcon(HugeIcons.strokeRoundedMegaphone01, size: 46),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(ref.tr('centre'), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15.5)),
            ),
            Text(
              fresh > 0 ? ref.tr('centreNewN', {'n': '$fresh'}) : ref.tr('centreHint'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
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
        Icon(Icons.chevron_right_rounded, color: p.text3),
      ]),
    );
  }
}

/// Content never grows wider than a comfortable column (tablets, computers).
class CentreColumn extends StatelessWidget {
  const CentreColumn({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) =>
      Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: child));
}

class CentreScreen extends ConsumerStatefulWidget {
  const CentreScreen({super.key});
  @override
  ConsumerState<CentreScreen> createState() => _CentreScreenState();
}

class _CentreScreenState extends ConsumerState<CentreScreen> {
  String _kind = '';
  bool _seen = false, _rooms = false;

  @override
  Widget build(BuildContext context) {
    // A new post or an answer refreshes the list by itself.
    ref.listen(pushTickProvider, (_, _) => ref.invalidate(centreProvider));
    // Opening the list is «seen» on the server: the home badge follows.
    ref.listen(centreProvider(''), (_, next) {
      if (_seen || !next.hasValue) return;
      _seen = true;
      ref.read(sessionProvider.notifier).reload();
    });
    final all = ref.watch(centreProvider(''));
    final v = _kind.isEmpty ? all : ref.watch(centreProvider(_kind));
    final ar = ref.watch(localeProvider) != 'en';
    final kinds = maps(all.valueOrNull?['kinds']);
    final rooms = maps(all.valueOrNull?['rooms']);
    // The centres closed or moved to another governorate while he was inside.
    final inRooms = _rooms && rooms.isNotEmpty;
    final waiting = rooms.where((r) => (num0(r['unread']) > 0 || r['my_seen'] == false) && map(r['my'])['mute'] != true).length;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: FittedBox(fit: BoxFit.scaleDown, child: Text(ref.tr('centre'))),
      ),
      body: GlassBackdrop(
        child: SafeArea(
          child: CentreColumn(
            child: Column(children: [
              if (rooms.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 6, 18, 6),
                  child: _Tabs(
                    rooms: inRooms,
                    waiting: waiting,
                    onChanged: (v) => setState(() => _rooms = v),
                  ),
                ),
              if (kinds.isNotEmpty && !inRooms)
                SizedBox(
                  height: 46,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
                    children: [
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: Pill(ref.tr('all'), key: const ValueKey('centre-kind-all'), on: _kind.isEmpty, onTap: () => setState(() => _kind = '')),
                      ),
                      for (final k in kinds)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: Pill(str(k[ar ? 'ar' : 'en']), key: ValueKey('centre-kind-${str(k['id'])}'), on: _kind == str(k['id']),
                              onTap: () => setState(() => _kind = str(k['id']))),
                        ),
                    ],
                  ),
                ),
              Expanded(
                child: FyonaRefresh(
                  color: Fy.primary,
                  onRefresh: () async {
                    ref.invalidate(centreProvider);
                    await ref.read(sessionProvider.notifier).reload();
                  },
                  child: v.when(
                    skipLoadingOnRefresh: true,
                    loading: () => ListView(children: const [Loading()]),
                    error: (e, _) => ListView(children: [
                      ErrorView(e is ApiError ? e.message : '$e', onRetry: () => ref.invalidate(centreProvider), retryLabel: ref.tr('retry')),
                    ]),
                    data: (d) {
                      if (inRooms) {
                        return ListView.separated(
                          key: const ValueKey('centre-rooms'),
                          padding: const EdgeInsets.fromLTRB(18, 8, 18, 30),
                          itemCount: rooms.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
                          itemBuilder: (_, i) => RoomCard(room: rooms[i]),
                        );
                      }
                      final items = maps(d['items']);
                      if (items.isEmpty) return ListView(children: [Empty(ref.tr('centreEmpty'), icon: HugeIcons.strokeRoundedMegaphone01)]);
                      return ListView.separated(
                        padding: const EdgeInsets.fromLTRB(18, 8, 18, 30),
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (_, i) => PostCard(post: items[i]),
                      );
                    },
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Posts | discussion centres, one sliding pill.
class _Tabs extends ConsumerWidget {
  const _Tabs({required this.rooms, required this.waiting, required this.onChanged});
  final bool rooms;
  final int waiting;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.fy;
    Widget side(bool v, HIcon icon, String label, [int badge = 0]) {
      final on = rooms == v;
      final color = on ? Colors.white : p.text2;
      return Expanded(
        child: GestureDetector(
          key: ValueKey(v ? 'centre-tab-rooms' : 'centre-tab-posts'),
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.selectionClick();
            onChanged(v);
          },
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Ic(icon, size: 18, color: color),
                  const SizedBox(width: 7),
                  Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: 14)),
                  if (badge > 0) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                      decoration: BoxDecoration(color: on ? Colors.white : Fy.danger, borderRadius: BorderRadius.circular(99)),
                      child: Text('$badge', style: TextStyle(color: on ? Fy.primary : Colors.white, fontSize: 11.5, fontWeight: FontWeight.w900)),
                    ),
                  ],
                ]),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      height: 48,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: p.surface2, borderRadius: BorderRadius.circular(16), border: Border.all(color: p.border)),
      child: Stack(children: [
        AnimatedAlign(
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          alignment: rooms ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
          child: FractionallySizedBox(
            widthFactor: .5,
            heightFactor: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), gradient: const LinearGradient(colors: [Fy.primaryLight, Fy.primary])),
            ),
          ),
        ),
        Row(children: [
          side(false, HugeIcons.strokeRoundedNews, ref.tr('centrePosts')),
          side(true, HugeIcons.strokeRoundedBubbleChat, ref.tr('centreRooms'), waiting),
        ]),
      ]),
    );
  }
}

/// A discussion centre in the list, like a conversation: the last message,
/// when, and what he has not read.
class RoomCard extends ConsumerWidget {
  const RoomCard({super.key, required this.room});
  final Map<String, dynamic> room;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.fy;
    final (color, icon) = centreLook('room');
    final last = map(room['last']);
    final unread = num0(room['unread']).toInt();
    final mute = map(room['my'])['mute'] == true;
    final regions = maps(optionsOf(room)['regions']);
    final said = last.isEmpty
        ? str(room['body'], ref.tr('centreRoomEmpty'))
        : '${last['mine'] == true ? ref.tr('centreYou') : str(last['author'])}: ${str(last['body']).isEmpty ? ref.tr('centrePhoto') : str(last['body'])}';
    return Box(
      key: ValueKey('room-${str(room['id'])}'),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PostScreen(id: str(room['id']), preview: room))),
      child: Row(children: [
        GlassIcon(icon, size: 50, color: color),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(str(room['title']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15.5))),
              const SizedBox(width: 6),
              if (last.isNotEmpty) Text(chatWhen(date(last['created_at']), ref), style: TextStyle(color: unread > 0 ? Fy.primary : p.text3, fontSize: 11.5, fontWeight: FontWeight.w700)),
            ]),
            const SizedBox(height: 3),
            Row(children: [
              Expanded(
                child: Text(said,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: unread > 0 ? p.text : p.text2, fontSize: 13, height: 1.6, fontWeight: unread > 0 ? FontWeight.w800 : FontWeight.w600)),
              ),
              if (mute) Padding(padding: const EdgeInsetsDirectional.only(start: 6), child: Ic(HugeIcons.strokeRoundedNotificationOff01, size: 16, color: p.text3)),
              if (room['open'] == false) Padding(padding: const EdgeInsetsDirectional.only(start: 6), child: Ic(HugeIcons.strokeRoundedSquareLock02, size: 16, color: p.text3)),
              if (unread > 0)
                Container(
                  margin: const EdgeInsetsDirectional.only(start: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                  decoration: BoxDecoration(color: mute ? p.text3 : Fy.danger, borderRadius: BorderRadius.circular(99)),
                  child: Text(unread > 99 ? '99+' : '$unread', style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w900)),
                ),
            ]),
            if (regions.isNotEmpty) ...[const SizedBox(height: 5), RegionsLine(regions)],
          ]),
        ),
      ]),
    );
  }
}

class RegionsLine extends ConsumerWidget {
  const RegionsLine(this.regions, {super.key});
  final List<Map<String, dynamic>> regions;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final names = regions.map((r) => str(r[ref.isEn ? 'en' : 'ar'])).where((x) => x.isNotEmpty).join(ref.isEn ? ', ' : '، ');
    return Row(children: [
      const Ic(HugeIcons.strokeRoundedLocation01, size: 14, color: Color(0xFF0F766E)),
      const SizedBox(width: 4),
      Expanded(
          child: Text(names, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF0F766E), fontSize: 12, fontWeight: FontWeight.w800))),
    ]);
  }
}

class KindChip extends ConsumerWidget {
  const KindChip(this.post, {super.key});
  final Map<String, dynamic> post;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (color, icon) = centreLook(str(post['kind']));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: color.withValues(alpha: .13), borderRadius: BorderRadius.circular(99)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Ic(icon, size: 15, color: color),
        const SizedBox(width: 6),
        Text(str(post[ref.isEn ? 'kind_en' : 'kind_ar']), style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: 12)),
      ]),
    );
  }
}

/// One post in the list: its kind, title, the start of its details, its first
/// picture and what else it carries.
class PostCard extends ConsumerWidget {
  const PostCard({super.key, required this.post});
  final Map<String, dynamic> post;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.fy;
    final lang = ref.watch(localeProvider);
    final files = maps(post['files']);
    final cover = coverOf(post);
    final pdfs = files.where((f) => str(f['kind']) == 'pdf').length;
    final videos = files.where((f) => str(f['kind']) == 'video').length + (str(post['link']).isNotEmpty ? 1 : 0);
    final pics = files.where((f) => str(f['kind']) == 'image').length;
    final fresh = post['new'] == true;
    final reactions = map(post['reactions']);
    Widget count(HIcon icon, String text) => Row(mainAxisSize: MainAxisSize.min, children: [
          Ic(icon, size: 16, color: p.text3),
          const SizedBox(width: 4),
          Text(text, style: TextStyle(color: p.text2, fontSize: 12, fontWeight: FontWeight.w700)),
        ]);
    final foot = [
      if (reactions.isNotEmpty) ReactionsLine(reactions),
      if (pics > 1) count(HugeIcons.strokeRoundedImage01, '$pics'),
      if (pdfs > 0) count(HugeIcons.strokeRoundedPdf01, 'PDF${pdfs > 1 ? ' $pdfs' : ''}'),
      if (videos > 0) count(HugeIcons.strokeRoundedPlayCircle, ref.tr('centreVideo')),
      if (post['comments_on'] == true || num0(post['comments']) > 0) count(HugeIcons.strokeRoundedComment01, '${num0(post['comments']).toInt()}'),
      if (post['views'] != null) count(HugeIcons.strokeRoundedView, '${num0(post['views']).toInt()}'),
    ];
    return Box(
      key: ValueKey('post-${str(post['id'])}'),
      padding: EdgeInsets.zero,
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PostScreen(id: str(post['id']), preview: post))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // «banner» puts its title on the picture itself.
        if (cover != null && templateOf(post) != 'banner')
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            child: AspectRatio(aspectRatio: 16 / 9, child: CentrePicture(postId: str(post['id']), fileId: str(cover['id']))),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              KindChip(post),
              if (post['pinned'] == true) ...[const SizedBox(width: 8), Ic(HugeIcons.strokeRoundedPin, size: 15, color: p.text3)],
              const Spacer(),
              if (fresh)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: Fy.danger, borderRadius: BorderRadius.circular(99)),
                  child: Text(ref.tr('centreNew'), style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900)),
                )
              else
                Text(fmtDate(date(post['published_at']), lang), style: TextStyle(color: p.text3, fontSize: 11.5)),
            ]),
            const SizedBox(height: 10),
            PostFace(post: post),
            if (foot.isNotEmpty) ...[const SizedBox(height: 10), Wrap(spacing: 12, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: foot)],
          ]),
        ),
      ]),
    );
  }
}

/// «🔥 3  👍 2» — the most used first.
class ReactionsLine extends StatelessWidget {
  const ReactionsLine(this.reactions, {super.key});
  final Map<String, dynamic> reactions;
  @override
  Widget build(BuildContext context) {
    final all = reactions.entries.toList()..sort((a, b) => num0(b.value).compareTo(num0(a.value)));
    final total = all.fold<int>(0, (s, e) => s + num0(e.value).toInt());
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text(all.take(3).map((e) => e.key).join(), style: const TextStyle(fontSize: 13)),
      const SizedBox(width: 4),
      Text('$total', style: TextStyle(color: context.fy.text2, fontSize: 12, fontWeight: FontWeight.w800)),
    ]);
  }
}

class CentrePicture extends ConsumerWidget {
  const CentrePicture({super.key, required this.postId, required this.fileId, this.fit = BoxFit.cover});
  final String postId, fileId;
  final BoxFit fit;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(centreImageProvider((postId, fileId)));
    final p = context.fy;
    return v.when(
      loading: () => ColoredBox(color: p.surface2, child: const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.2)))),
      error: (_, _) => ColoredBox(color: p.surface2, child: Center(child: Ic(HugeIcons.strokeRoundedImage01, color: p.text3, size: 30))),
      data: (b) => Image.memory(b, fit: fit, gaplessPlayback: true,
          errorBuilder: (_, _, _) => ColoredBox(color: p.surface2, child: Center(child: Ic(HugeIcons.strokeRoundedImage01, color: p.text3, size: 30)))),
    );
  }
}

class CentreFile extends StatelessWidget {
  const CentreFile({super.key, required this.icon, required this.color, required this.title, required this.sub, required this.onTap});
  final HIcon icon;
  final Color color;
  final String title, sub;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    return Box(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Row(children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(color: color.withValues(alpha: .13), borderRadius: BorderRadius.circular(13)),
          child: Center(child: Ic(icon, color: color, size: 23)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, fontSize: fitText(title, 14.5, min: 12.5, from: 28, to: 90))),
            Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.text2, fontSize: 12)),
          ]),
        ),
        Icon(Icons.chevron_right_rounded, color: p.text3),
      ]),
    );
  }
}

class CentreImageScreen extends StatelessWidget {
  const CentreImageScreen({super.key, required this.postId, required this.fileId, required this.name});
  final String postId, fileId, name;
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: Text(name, style: const TextStyle(fontSize: 14))),
        body: InteractiveViewer(maxScale: 5, child: Center(child: CentrePicture(postId: postId, fileId: fileId, fit: BoxFit.contain))),
      );
}

/// A PDF of a post, read inside the app (pages are drawn on the phone).
class PdfScreen extends ConsumerStatefulWidget {
  const PdfScreen({super.key, required this.path, required this.name});
  final String path, name;
  @override
  ConsumerState<PdfScreen> createState() => _PdfScreenState();
}

class _PdfScreenState extends ConsumerState<PdfScreen> {
  late Future<Uint8List> _file = _load();

  Future<Uint8List> _load() async => Uint8List.fromList(await ref.read(apiProvider).bytes(widget.path));

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15))),
        body: FutureBuilder<Uint8List>(
          future: _file,
          builder: (c, s) {
            if (s.hasError) {
              return ErrorView(s.error is ApiError ? (s.error as ApiError).message : '${s.error}',
                  onRetry: () => setState(() => _file = _load()), retryLabel: ref.tr('retry'));
            }
            if (!s.hasData) return const Loading();
            return PdfPreview(
              build: (_) => s.data!,
              canChangePageFormat: false,
              canChangeOrientation: false,
              canDebug: false,
              allowPrinting: false,
              pdfFileName: widget.name,
              scrollViewDecoration: BoxDecoration(color: context.fy.bg),
            );
          },
        ),
      );
}

/// A video of a post, played inside the app from our server.
class VideoScreen extends StatefulWidget {
  const VideoScreen({super.key, required this.url, required this.name});
  final String url, name;
  @override
  State<VideoScreen> createState() => _VideoScreenState();
}

class _VideoScreenState extends State<VideoScreen> {
  late final WebViewController _c;

  @override
  void initState() {
    super.initState();
    final src = const HtmlEscape().convert(widget.url);
    _c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..loadHtmlString(
          '<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">'
          '<style>html,body{margin:0;height:100%;background:#000}video{width:100%;height:100%;object-fit:contain}</style></head>'
          '<body><video src="$src" controls autoplay playsinline controlsList="nodownload"></video></body></html>',
          baseUrl: AppConfig.api);
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
  }

  @override
  void dispose() {
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white,
            title: Text(widget.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14))),
        body: SafeArea(child: WebViewWidget(controller: _c)),
      );
}
