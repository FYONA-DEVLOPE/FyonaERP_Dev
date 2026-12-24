import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';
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

(Color, HIcon) centreLook(String kind) => switch (kind) {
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

String _size(int bytes) => bytes >= 1024 * 1024 ? '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB' : '${(bytes / 1024).ceil()} KB';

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
        Icon(Directionality.of(context) == TextDirection.rtl ? Icons.chevron_left_rounded : Icons.chevron_right_rounded, color: p.text3),
      ]),
    );
  }
}

/// Content never grows wider than a comfortable column (tablets, computers).
class _Column extends StatelessWidget {
  const _Column({required this.child});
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
  bool _seen = false;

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
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: FittedBox(fit: BoxFit.scaleDown, child: Text(ref.tr('centre'))),
      ),
      body: GlassBackdrop(
        child: SafeArea(
          child: _Column(
            child: Column(children: [
              if (kinds.isNotEmpty)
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

class _KindChip extends ConsumerWidget {
  const _KindChip(this.post);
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
    final cover = files.where((f) => str(f['kind']) == 'image').firstOrNull;
    final pdfs = files.where((f) => str(f['kind']) == 'pdf').length;
    final videos = files.where((f) => str(f['kind']) == 'video').length + (str(post['link']).isNotEmpty ? 1 : 0);
    final pics = files.where((f) => str(f['kind']) == 'image').length;
    final title = str(post['title']), body = str(post['body']);
    final fresh = post['new'] == true;
    Widget count(HIcon icon, String text) => Padding(
          padding: const EdgeInsetsDirectional.only(end: 12),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Ic(icon, size: 16, color: p.text3),
            const SizedBox(width: 4),
            Text(text, style: TextStyle(color: p.text2, fontSize: 12, fontWeight: FontWeight.w700)),
          ]),
        );
    return Box(
      key: ValueKey('post-${str(post['id'])}'),
      padding: EdgeInsets.zero,
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PostScreen(id: str(post['id']), preview: post))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (cover != null)
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            child: AspectRatio(aspectRatio: 16 / 9, child: _Picture(postId: str(post['id']), fileId: str(cover['id']))),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              _KindChip(post),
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
            Text(title, maxLines: 3, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: fitText(title, 17, min: 14, from: 30, to: 160), height: 1.45)),
            if (body.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(body, maxLines: 4, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.text2, fontSize: 13.5, height: 1.7)),
            ],
            const SizedBox(height: 10),
            Wrap(runSpacing: 6, children: [
              if (pics > 1) count(HugeIcons.strokeRoundedImage01, '$pics'),
              if (pdfs > 0) count(HugeIcons.strokeRoundedPdf01, 'PDF${pdfs > 1 ? ' $pdfs' : ''}'),
              if (videos > 0) count(HugeIcons.strokeRoundedPlayCircle, ref.tr('centreVideo')),
              if (post['comments_on'] == true || num0(post['comments']) > 0)
                count(HugeIcons.strokeRoundedComment01, '${num0(post['comments']).toInt()}'),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _Picture extends ConsumerWidget {
  const _Picture({required this.postId, required this.fileId, this.fit = BoxFit.cover});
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

/// The whole post: details, pictures, PDF and video files, and the discussion.
class PostScreen extends ConsumerStatefulWidget {
  const PostScreen({super.key, required this.id, this.preview});
  final String id;
  final Map<String, dynamic>? preview;
  @override
  ConsumerState<PostScreen> createState() => _PostScreenState();
}

class _PostScreenState extends ConsumerState<PostScreen> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  bool _sending = false;

  @override
  void dispose() {
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await ref.read(apiProvider).post('/partners/centre/posts/${widget.id}/comments', {'body': body});
      _text.clear();
      ref.invalidate(centrePostProvider(widget.id));
      ref.invalidate(centreProvider);
      await ref.read(centrePostProvider(widget.id).future);
      if (mounted && _scroll.hasClients) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
        });
      }
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message, error: true);
    } catch (_) {
      if (mounted) toast(context, ref.read(localeProvider) == 'en' ? 'Could not send' : 'تعذر الإرسال', error: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _delete(Map<String, dynamic> c) async {
    if (!await ask(context, ref.tr('centreDeleteComment'), str(c['body']), ok: ref.tr('delete'), cancel: ref.tr('cancel'), danger: true)) return;
    try {
      await ref.read(apiProvider).delete('/partners/centre/comments/${str(c['id'])}');
      ref.invalidate(centrePostProvider(widget.id));
      ref.invalidate(centreProvider);
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message, error: true);
    }
  }

  Future<void> _openFile(Map<String, dynamic> post, Map<String, dynamic> f) async {
    final kind = str(f['kind']);
    final path = '/partners/centre/posts/${str(post['id'])}/files/${str(f['id'])}';
    if (kind == 'image') {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => _ImageScreen(postId: str(post['id']), fileId: str(f['id']), name: str(f['name']))));
    } else if (kind == 'pdf') {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => PdfScreen(path: path, name: str(f['name']))));
    } else {
      try {
        final t = map(await ref.read(apiProvider).post('/partners/centre/file-token'));
        if (!mounted) return;
        Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => VideoScreen(url: '${AppConfig.api}$path?t=${Uri.encodeQueryComponent(str(t['token']))}', name: str(f['name']))));
      } on ApiError catch (e) {
        if (mounted) toast(context, e.message, error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(pushTickProvider, (_, _) => ref.invalidate(centrePostProvider(widget.id)));
    final v = ref.watch(centrePostProvider(widget.id));
    final p = context.fy;
    final lang = ref.watch(localeProvider);
    final post = map(v.valueOrNull?['post']).isNotEmpty ? map(v.valueOrNull?['post']) : (widget.preview ?? const <String, dynamic>{});
    final comments = maps(v.valueOrNull?['comments']);
    final open = post['comments_on'] == true;
    return Scaffold(
      appBar: AppBar(title: post.isEmpty ? Text(ref.tr('centre')) : FittedBox(fit: BoxFit.scaleDown, child: Text(str(post[ref.isEn ? 'kind_en' : 'kind_ar'])))),
      body: SafeArea(
        child: _Column(
          child: post.isEmpty
              ? (v.hasError
                  ? ErrorView(v.error is ApiError ? (v.error as ApiError).message : '${v.error}',
                      onRetry: () => ref.invalidate(centrePostProvider(widget.id)), retryLabel: ref.tr('retry'))
                  : const Loading())
              : Column(children: [
                  Expanded(
                    child: ListView(controller: _scroll, padding: const EdgeInsets.fromLTRB(18, 8, 18, 20), children: [
                      Row(children: [
                        _KindChip(post),
                        const Spacer(),
                        Text(fmtDateTime(date(post['published_at']), lang), style: TextStyle(color: p.text3, fontSize: 12)),
                      ]),
                      const SizedBox(height: 12),
                      SelectableText(str(post['title']),
                          style: TextStyle(fontWeight: FontWeight.w900, height: 1.5, fontSize: fitText(str(post['title']), 21, min: 16, from: 30, to: 180))),
                      if (str(post['body']).isNotEmpty) ...[
                        const SizedBox(height: 10),
                        SelectableText(str(post['body']),
                            key: const ValueKey('post-body'),
                            style: TextStyle(color: p.text, height: 1.85, fontSize: fitText(str(post['body']), 15.5, min: 13.5, from: 400, to: 3000))),
                      ],
                      for (final f in maps(post['files']).where((f) => str(f['kind']) == 'image')) ...[
                        const SizedBox(height: 12),
                        GestureDetector(
                          key: ValueKey('file-${str(f['id'])}'),
                          onTap: () => _openFile(post, f),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(18),
                            child: ConstrainedBox(
                              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .6),
                              child: _Picture(postId: str(post['id']), fileId: str(f['id']), fit: BoxFit.contain),
                            ),
                          ),
                        ),
                      ],
                      for (final f in maps(post['files']).where((f) => str(f['kind']) != 'image')) ...[
                        const SizedBox(height: 10),
                        _FileTile(
                          key: ValueKey('file-${str(f['id'])}'),
                          icon: str(f['kind']) == 'pdf' ? HugeIcons.strokeRoundedPdf01 : HugeIcons.strokeRoundedPlayCircle,
                          color: str(f['kind']) == 'pdf' ? Fy.danger : const Color(0xFF7C3AED),
                          title: str(f['name']),
                          sub: '${ref.tr(str(f['kind']) == 'pdf' ? 'centreOpenPdf' : 'centrePlay')} · ${_size(num0(f['size']).toInt())}',
                          onTap: () => _openFile(post, f),
                        ),
                      ],
                      if (str(post['link']).isNotEmpty) ...[
                        const SizedBox(height: 10),
                        _FileTile(
                          key: const ValueKey('post-link'),
                          icon: HugeIcons.strokeRoundedLink01,
                          color: Fy.info,
                          title: ref.tr('centreLink'),
                          sub: Uri.tryParse(str(post['link']))?.host ?? str(post['link']),
                          onTap: () => launchUrl(Uri.parse(str(post['link'])), mode: LaunchMode.externalApplication),
                        ),
                      ],
                      const SizedBox(height: 20),
                      Row(children: [
                        Ic(HugeIcons.strokeRoundedComment01, color: p.text2, size: 19),
                        const SizedBox(width: 8),
                        Text('${ref.tr('centreDiscussion')} (${comments.length})', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                      ]),
                      const SizedBox(height: 10),
                      if (comments.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          child: Text(ref.tr(open ? 'centreFirst' : 'centreClosed'), textAlign: TextAlign.center, style: TextStyle(color: p.text3)),
                        ),
                      for (final c in comments)
                        _Comment(c: c, lang: lang, onLongPress: c['mine'] == true ? () => _delete(c) : null),
                      if (!open && comments.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(ref.tr('centreClosed'), textAlign: TextAlign.center, style: TextStyle(color: p.text3, fontSize: 12.5)),
                        ),
                    ]),
                  ),
                  if (open)
                    Container(
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                      decoration: BoxDecoration(color: p.surface, border: Border(top: BorderSide(color: p.border))),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Expanded(
                          child: TextField(
                            key: const ValueKey('comment-field'),
                            controller: _text,
                            minLines: 1,
                            maxLines: 4,
                            maxLength: 1500,
                            textInputAction: TextInputAction.newline,
                            decoration: InputDecoration(hintText: ref.tr('centreWrite'), counterText: '', isDense: true),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filled(
                          key: const ValueKey('comment-send'),
                          style: IconButton.styleFrom(backgroundColor: Fy.primary, foregroundColor: Colors.white, minimumSize: const Size(46, 46)),
                          onPressed: _sending ? null : _send,
                          icon: _sending
                              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white))
                              : const Ic(HugeIcons.strokeRoundedSent, color: Colors.white, size: 20),
                        ),
                      ]),
                    ),
                ]),
        ),
      ),
    );
  }
}

class _FileTile extends StatelessWidget {
  const _FileTile({super.key, required this.icon, required this.color, required this.title, required this.sub, required this.onTap});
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
        Icon(Directionality.of(context) == TextDirection.rtl ? Icons.chevron_left_rounded : Icons.chevron_right_rounded, color: p.text3),
      ]),
    );
  }
}

class _Comment extends StatelessWidget {
  const _Comment({required this.c, required this.lang, this.onLongPress});
  final Map<String, dynamic> c;
  final String lang;
  final VoidCallback? onLongPress;
  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    final admin = c['admin'] == true, mine = c['mine'] == true;
    final name = str(c['author']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CircleAvatar(
          radius: 17,
          backgroundColor: admin ? Fy.primary : p.surface2,
          child: admin
              ? const Ic(HugeIcons.strokeRoundedMegaphone01, color: Colors.white, size: 16)
              : Text(name.isEmpty ? '?' : name.characters.first, style: TextStyle(color: p.text, fontWeight: FontWeight.w900, fontSize: 14)),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: GestureDetector(
            onLongPress: onLongPress,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
              decoration: BoxDecoration(
                color: admin ? Fy.primary.withValues(alpha: p.dark ? .2 : .08) : (mine ? p.surface2 : p.surface),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: admin ? Fy.primary.withValues(alpha: .35) : p.border),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(
                    child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5, color: admin ? Fy.primary : p.text)),
                  ),
                  const SizedBox(width: 8),
                  Text(fmtDateTime(date(c['created_at']), lang), style: TextStyle(color: p.text3, fontSize: 10.5)),
                ]),
                const SizedBox(height: 4),
                Text(str(c['body']), style: TextStyle(height: 1.65, fontSize: fitText(str(c['body']), 14, min: 12.5, from: 200, to: 1200), color: p.text)),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

class _ImageScreen extends StatelessWidget {
  const _ImageScreen({required this.postId, required this.fileId, required this.name});
  final String postId, fileId, name;
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: Text(name, style: const TextStyle(fontSize: 14))),
        body: InteractiveViewer(maxScale: 5, child: Center(child: _Picture(postId: postId, fileId: fileId, fit: BoxFit.contain))),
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
