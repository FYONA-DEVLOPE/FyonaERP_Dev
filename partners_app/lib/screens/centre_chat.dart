import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:url_launcher/url_launcher.dart';

import '../core/api.dart';
import '../core/config.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/push.dart';
import '../core/theme.dart';
import '../widgets/ui.dart';
import 'centre.dart';
import 'centre_templates.dart';

/// The post with its discussion, or a discussion centre on its own (owner
/// 25-12c: interactive, elegant conversations). What a marketer may do here is
/// the administration's choice (`options.features`); the server refuses the
/// rest whatever this screen shows.

const _others = [Color(0xFF2563EB), Color(0xFF0F766E), Color(0xFF7C3AED), Color(0xFFB45309), Color(0xFFBE185D), Color(0xFF4D7C0F), Color(0xFF0E7490)];

/// Each writer keeps one colour in every conversation.
Color colorOf(String name) => _others[name.codeUnits.fold<int>(0, (s, c) => (s * 31 + c) & 0xFFFFFF) % _others.length];

String chatTime(DateTime? d, String lang) => d == null ? '' : DateFormat('h:mm a', lang == 'en' ? 'en' : 'ar').format(d);

String chatDay(DateTime d, WidgetRef ref) {
  final now = DateTime.now();
  final days = DateTime(now.year, now.month, now.day).difference(DateTime(d.year, d.month, d.day)).inHours;
  if (days < 12) return ref.tr('centreToday');
  if (days < 36) return ref.tr('centreYesterday');
  return fmtDate(d, ref.watch(localeProvider));
}

/// The time today, «أمس», or the date.
String chatWhen(DateTime? d, WidgetRef ref) {
  if (d == null) return '';
  final now = DateTime.now();
  return d.year == now.year && d.month == now.month && d.day == now.day ? chatTime(d, ref.watch(localeProvider)) : chatDay(d, ref);
}

final _link = RegExp(r'(https?://|www\.)[^\s]+', caseSensitive: false);

class PostScreen extends ConsumerStatefulWidget {
  const PostScreen({super.key, required this.id, this.preview});
  final String id;
  final Map<String, dynamic>? preview;
  @override
  ConsumerState<PostScreen> createState() => _PostScreenState();
}

class _PostScreenState extends ConsumerState<PostScreen> with WidgetsBindingObserver {
  final _text = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  bool _sending = false, _marking = false, _away = false;
  Timer? _poll;
  // What the server answered last (a reaction or a vote answers with the post).
  Map<String, dynamic>? _live;
  String _seenText = '';
  Map<String, dynamic>? _replyTo, _editing;

  String get _path => '/partners/centre/posts/${widget.id}';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // New messages show by themselves while he reads.
    _poll = Timer.periodic(const Duration(seconds: 6), (_) {
      if (_away || _marking || !mounted) return;
      ref.invalidate(centrePostProvider(widget.id));
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) => _away = s != AppLifecycleState.resumed;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _text.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _take(Map<String, dynamic> d) {
    if (map(d['post']).isEmpty) return;
    final text = jsonEncode(d);
    if (text == _seenText) return;                 // nothing new: nothing is redrawn
    _seenText = text;
    setState(() => _live = d);
  }

  void _say(Object e) {
    if (!mounted) return;
    toast(context, e is ApiError ? e.message : ref.read(localeProvider) == 'en' ? 'Could not send. Check your connection.' : 'تعذر الإرسال، تحقق من اتصالك', error: true);
  }

  Future<void> _mark(String kind, [String value = '', String? comment]) async {
    if (_marking) return;
    _marking = true;
    HapticFeedback.selectionClick();
    try {
      _take(map(await ref.read(apiProvider).post('$_path/mark', {'kind': kind, 'value': value, 'comment_id': ?comment})));
      ref.invalidate(centreProvider);
    } catch (e) {
      _say(e);
    } finally {
      _marking = false;
    }
  }

  Future<void> _refresh({bool toEnd = false}) async {
    ref.invalidate(centrePostProvider(widget.id));
    ref.invalidate(centreProvider);
    await ref.read(centrePostProvider(widget.id).future);
    if (!toEnd || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      // A centre is drawn from its newest message up.
      final end = map(_live?['post'])['room'] == true ? 0.0 : _scroll.position.maxScrollExtent;
      _scroll.animateTo(end, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    });
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    final edit = _editing, reply = _replyTo;
    try {
      final api = ref.read(apiProvider);
      if (edit != null) {
        await api.put('/partners/centre/comments/${str(edit['id'])}', {'body': body});
      } else {
        await api.post('$_path/comments', {'body': body, if (reply != null) 'reply_to': str(reply['id'])});
      }
      _text.clear();
      if (mounted) setState(() => _editing = _replyTo = null);
      await _refresh(toEnd: edit == null);
    } catch (e) {
      _say(e);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _attach() async {
    final src = await sheet<ImageSource>(context, title: ref.tr('centreAttach'), builder: (c) => Row(children: [
          Expanded(child: Btn(ref.tr('centreGallery'), kind: BtnKind.ghost, icon: HugeIcons.strokeRoundedImage01, onPressed: () => Navigator.pop(c, ImageSource.gallery))),
          const SizedBox(width: 10),
          Expanded(child: Btn(ref.tr('centreCamera'), kind: BtnKind.ghost, icon: HugeIcons.strokeRoundedCamera01, onPressed: () => Navigator.pop(c, ImageSource.camera))),
        ]));
    if (src == null || !mounted) return;
    try {
      final x = await ImagePicker().pickImage(source: src, maxWidth: 1600, imageQuality: 82);
      if (x == null || !mounted) return;
      setState(() => _sending = true);
      final reply = _replyTo;
      await ref.read(apiProvider).upload('$_path/pictures', {'body': _text.text.trim(), if (reply != null) 'reply_to': str(reply['id'])}, await x.readAsBytes(), x.name);
      _text.clear();
      if (mounted) setState(() => _replyTo = null);
      await _refresh(toEnd: true);
    } catch (e) {
      _say(e);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _delete(Map<String, dynamic> c) async {
    if (!await ask(context, ref.tr('centreDeleteComment'), str(c['body']), ok: ref.tr('delete'), cancel: ref.tr('cancel'), danger: true)) return;
    try {
      await ref.read(apiProvider).delete('/partners/centre/comments/${str(c['id'])}');
      await _refresh();
    } catch (e) {
      _say(e);
    }
  }

  void _reply(Map<String, dynamic> c) {
    HapticFeedback.selectionClick();
    setState(() {
      _editing = null;
      _replyTo = c;
    });
    _focus.requestFocus();
  }

  /// Everything he may do with one message, and nothing he may not.
  Future<void> _actions(Map<String, dynamic> post, Map<String, dynamic> c, List<String> marks) async {
    final mine = c['mine'] == true, open = _canWrite(post);
    final body = str(c['body']), url = _link.firstMatch(body)?.group(0);
    final sent = date(c['created_at']);
    final young = sent != null && DateTime.now().difference(sent).inMinutes < 15;
    // A server older than the powers let everybody delete his own.
    final old = optionsOf(post).isEmpty;
    HapticFeedback.mediumImpact();
    final rows = <(String, HIcon, String, Color?)>[
      if (open && may(post, 'replies')) ('reply', HugeIcons.strokeRoundedArrowTurnBackward, 'centreReply', null),
      if (body.isNotEmpty) ('copy', HugeIcons.strokeRoundedCopy01, 'centreCopy', null),
      if (url != null) ('link', HugeIcons.strokeRoundedLink01, 'centreOpenLink', null),
      if (mine && open && young && body.isNotEmpty && may(post, 'edit')) ('edit', HugeIcons.strokeRoundedEdit02, 'centreEdit', null),
      if (mine && (old || may(post, 'delete'))) ('delete', HugeIcons.strokeRoundedDelete02, 'delete', Fy.danger),
      if (!mine && c['admin'] != true && may(post, 'report')) ('report', HugeIcons.strokeRoundedFlag01, 'centreReport', Fy.danger),
    ];
    final did = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: context.fy.bg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (s) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (may(post, 'reactions') && marks.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(children: [
                    for (final m in marks)
                      InkResponse(
                        key: ValueKey('react-$m'),
                        onTap: () => Navigator.pop(s, 'react:$m'),
                        child: Container(
                          width: 46,
                          height: 46,
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          decoration: BoxDecoration(shape: BoxShape.circle, color: str(c['my_react']) == m ? Fy.primary.withValues(alpha: .2) : s.fy.surface2),
                          child: Center(child: Text(m, style: const TextStyle(fontSize: 23))),
                        ),
                      ),
                  ]),
                ),
              ),
            for (final (id, icon, label, color) in rows)
              ListTile(
                key: ValueKey('msg-$id'),
                dense: true,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                leading: Ic(icon, color: color ?? s.fy.text2, size: 22),
                title: Text(ref.tr(label), style: TextStyle(color: color ?? s.fy.text, fontWeight: FontWeight.w800, fontSize: 14.5)),
                onTap: () => Navigator.pop(s, id),
              ),
          ]),
        ),
      ),
    );
    if (did == null || !mounted) return;
    switch (did) {
      case 'reply':
        _reply(c);
      case 'copy':
        await Clipboard.setData(ClipboardData(text: body));
        if (mounted) toast(context, ref.tr('centreCopied'));
      case 'link':
        launchUrl(Uri.parse(url!.toLowerCase().startsWith('http') ? url : 'https://$url'), mode: LaunchMode.externalApplication);
      case 'edit':
        setState(() {
          _replyTo = null;
          _editing = c;
          _text.text = body;
        });
        _focus.requestFocus();
      case 'delete':
        await _delete(c);
      case 'report':
        if (await ask(context, ref.tr('centreReportAsk'), body, ok: ref.tr('centreReport'), cancel: ref.tr('cancel'), danger: true)) {
          await _mark('report', '', str(c['id']));
          if (mounted) toast(context, ref.tr('centreReported'));
        }
      default:
        await _mark('react', did.substring(6), str(c['id']));
    }
  }

  Future<void> _openFile(Map<String, dynamic> post, Map<String, dynamic> f) async {
    final kind = str(f['kind']);
    final path = '$_path/files/${str(f['id'])}';
    if (kind == 'image') {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => CentreImageScreen(postId: widget.id, fileId: str(f['id']), name: str(f['name']))));
    } else if (kind == 'pdf') {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => PdfScreen(path: path, name: str(f['name']))));
    } else {
      try {
        final t = map(await ref.read(apiProvider).post('/partners/centre/file-token'));
        if (!mounted) return;
        Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => VideoScreen(url: '${AppConfig.api}$path?t=${Uri.encodeQueryComponent(str(t['token']))}', name: str(f['name']))));
      } catch (e) {
        _say(e);
      }
    }
  }

  bool _canWrite(Map<String, dynamic> post) => post['comments_on'] == true && map(post['my'])['banned'] != true;

  void _about(Map<String, dynamic> post) {
    final names = [for (final n in (post['member_names'] as List? ?? const [])) '$n'];
    final rules = str(optionsOf(post)['rules']), body = str(post['body']);
    final regions = maps(optionsOf(post)['regions']);
    sheet<void>(context, title: str(post['title']), builder: (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (regions.isNotEmpty) ...[RegionsLine(regions), const SizedBox(height: 12)],
          if (body.isNotEmpty) ...[Text(body, style: TextStyle(color: c.fy.text2, height: 1.7)), const SizedBox(height: 14)],
          if (rules.isNotEmpty) ...[
            _Rules(rules),
            const SizedBox(height: 14),
          ],
          if (names.isNotEmpty) ...[
            Text('${ref.tr('centreMembersTitle')} (${num0(post['members']).toInt()})', style: const TextStyle(fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            for (final n in names)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(children: [
                  _Face(name: n, size: 34),
                  const SizedBox(width: 10),
                  Expanded(child: Text(n, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
                ]),
              ),
          ],
        ]));
  }

  /// The messages as bubbles, oldest first, with a line for each day.
  List<Widget> _bubbles(Map<String, dynamic> post, List<Map<String, dynamic>> all, List<String> marks) {
    final byId = {for (final c in all) str(c['id']): c};
    final out = <Widget>[];
    DateTime? day;
    Map<String, dynamic>? before;
    for (final c in all) {
      final at = date(c['created_at']) ?? DateTime.now();
      final d = DateTime(at.year, at.month, at.day);
      if (day != d) {
        out.add(_Day(chatDay(d, ref), key: ValueKey('day-$d')));
        day = d;
        before = null;
      }
      final prev = date(before?['created_at']);
      final same = before != null && c['mine'] == before['mine'] && c['admin'] == before['admin'] && str(c['author']) == str(before['author']) && prev != null && at.difference(prev).inMinutes < 5;
      final bubble = _Bubble(
        c: c,
        postId: widget.id,
        first: !same,
        quoted: c['reply_to'] == null ? null : byId[str(c['reply_to'])],
        onLong: () => _actions(post, c, marks),
        onReact: may(post, 'reactions') ? (m) => _mark('react', m, str(c['id'])) : null,
        onPicture: () => _openFile(post, map(c['file'])),
      );
      out.add(_canWrite(post) && may(post, 'replies')
          ? Dismissible(
              key: ValueKey('swipe-${str(c['id'])}'),
              direction: DismissDirection.startToEnd,
              dismissThresholds: const {DismissDirection.startToEnd: .18},
              confirmDismiss: (_) async {
                _reply(c);
                return false;
              },
              background: const Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(padding: EdgeInsets.all(8), child: Ic(HugeIcons.strokeRoundedArrowTurnBackward, color: Fy.primary, size: 22)),
              ),
              child: bubble,
            )
          : KeyedSubtree(key: ValueKey('msg-row-${str(c['id'])}'), child: bubble));
      before = c;
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(pushTickProvider, (_, _) => ref.invalidate(centrePostProvider(widget.id)));
    ref.listen(centrePostProvider(widget.id), (_, next) {
      if (next.hasValue && !next.isLoading) _take(next.value!);
    });
    final v = ref.watch(centrePostProvider(widget.id));
    final data = _live ?? v.valueOrNull;
    final post = map(data?['post']).isNotEmpty ? map(data!['post']) : (widget.preview ?? const <String, dynamic>{});
    final comments = maps(data?['comments']);
    final marks = [for (final x in (data?['marks'] as List? ?? const [])) '$x'];
    if (post.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(ref.tr('centre'))),
        body: v.hasError
            ? ErrorView(v.error is ApiError ? (v.error as ApiError).message : '${v.error}',
                onRetry: () => ref.invalidate(centrePostProvider(widget.id)), retryLabel: ref.tr('retry'))
            : const Loading(),
      );
    }
    final room = post['room'] == true;
    final pinned = comments.where((c) => c['pinned'] == true).lastOrNull;
    final bubbles = _bubbles(post, comments, marks);
    final loading = data == null && !v.hasError;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: room ? _roomTitle(post) : FittedBox(fit: BoxFit.scaleDown, child: Text(str(post[ref.isEn ? 'kind_en' : 'kind_ar']))),
        actions: [
          if (map(post['my']).isNotEmpty) _muteButton(post),
          if (room) ...[
            IconButton(key: const ValueKey('room-about'), tooltip: ref.tr('centreMembersTitle'), onPressed: () => _about(post), icon: Ic(HugeIcons.strokeRoundedInformationCircle, color: context.fy.text2)),
          ],
          const SizedBox(width: 6),
        ],
      ),
      body: SafeArea(
        child: CentreColumn(
          child: Column(children: [
            if (room && pinned != null) _Pinned(pinned),
            Expanded(
              child: room
                  ? bubbles.isEmpty
                      ? Center(
                          child: loading
                              ? const Loading()
                              : SingleChildScrollView(
                                  child: Column(children: [
                                    Empty(ref.tr(_canWrite(post) ? 'centreRoomEmpty' : 'centreRoomClosed'), icon: HugeIcons.strokeRoundedBubbleChat),
                                    if (str(optionsOf(post)['rules']).isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 18), child: _Rules(str(optionsOf(post)['rules']))),
                                  ]),
                                ),
                        )
                      : ListView.builder(
                          key: const ValueKey('room-messages'),
                          controller: _scroll,
                          reverse: true,
                          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                          itemCount: bubbles.length,
                          itemBuilder: (_, i) => bubbles[bubbles.length - 1 - i],
                        )
                  : ListView(controller: _scroll, padding: const EdgeInsets.fromLTRB(16, 8, 16, 20), children: [
                      ..._postBody(post, marks),
                      const SizedBox(height: 20),
                      Row(children: [
                        Ic(HugeIcons.strokeRoundedComment01, color: context.fy.text2, size: 19),
                        const SizedBox(width: 8),
                        Text('${ref.tr('centreDiscussion')} (${comments.length})', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                      ]),
                      if (pinned != null) Padding(padding: const EdgeInsets.only(top: 8), child: _Pinned(pinned)),
                      if (comments.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: loading ? const Loading() : Text(ref.tr(_canWrite(post) ? 'centreFirst' : 'centreClosed'), textAlign: TextAlign.center, style: TextStyle(color: context.fy.text3)),
                        ),
                      ...bubbles,
                    ]),
            ),
            _composer(post, room),
          ]),
        ),
      ),
    );
  }

  Widget _roomTitle(Map<String, dynamic> post) {
    final (color, icon) = centreLook('room');
    final n = num0(post['members']).toInt();
    return InkWell(
      onTap: () => _about(post),
      child: Row(children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [color, deep(color)])),
          child: Center(child: Ic(icon, color: Colors.white, size: 21)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(str(post['title']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15.5, height: 1.4)),
            if (n > 0) Text(ref.tr('centreMembers', {'n': '$n'}), maxLines: 1, style: TextStyle(color: context.fy.text2, fontSize: 11.5, height: 1.4, fontWeight: FontWeight.w600)),
          ]),
        ),
      ]),
    );
  }

  Widget _muteButton(Map<String, dynamic> post) {
    final mute = map(post['my'])['mute'] == true;
    return IconButton(
      key: const ValueKey('room-mute'),
      tooltip: ref.tr(mute ? 'centreUnmute' : 'centreMute'),
      onPressed: () async {
        await _mark('mute');
        if (mounted) toast(context, ref.tr(mute ? 'centreUnmuted' : 'centreMuted'));
      },
      icon: Ic(mute ? HugeIcons.strokeRoundedNotificationOff01 : HugeIcons.strokeRoundedNotification01, color: mute ? Fy.danger : context.fy.text2),
    );
  }

  List<Widget> _postBody(Map<String, dynamic> post, List<String> marks) {
    final p = context.fy;
    final lang = ref.watch(localeProvider);
    final cover = coverOf(post);
    final files = maps(post['files']);
    final mine = str(map(post['my'])['react']);
    final reactions = map(post['reactions']);
    return [
      Row(children: [
        KindChip(post),
        const SizedBox(width: 8),
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (post['views'] != null) ...[
                  Ic(HugeIcons.strokeRoundedView, size: 15, color: p.text3),
                  const SizedBox(width: 4),
                  Text('${num0(post['views']).toInt()}', style: TextStyle(color: p.text3, fontSize: 12)),
                  const SizedBox(width: 10),
                ],
                Text(fmtDateTime(date(post['published_at']), lang), style: TextStyle(color: p.text3, fontSize: 12)),
              ]),
            ),
          ),
        ),
      ]),
      const SizedBox(height: 12),
      PostFace(post: post, full: true, onTap: map(post['my']).isEmpty ? null : (kind, [value = '']) => _mark(kind, value)),
      for (final f in files.where((f) => str(f['kind']) == 'image' && !(templateOf(post) == 'banner' && f['id'] == cover?['id']))) ...[
        const SizedBox(height: 12),
        GestureDetector(
          key: ValueKey('file-${str(f['id'])}'),
          onTap: () => _openFile(post, f),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .6),
              child: CentrePicture(postId: widget.id, fileId: str(f['id']), fit: BoxFit.contain),
            ),
          ),
        ),
      ],
      for (final f in files.where((f) => str(f['kind']) != 'image')) ...[
        const SizedBox(height: 10),
        CentreFile(
          key: ValueKey('file-${str(f['id'])}'),
          icon: str(f['kind']) == 'pdf' ? HugeIcons.strokeRoundedPdf01 : HugeIcons.strokeRoundedPlayCircle,
          color: str(f['kind']) == 'pdf' ? Fy.danger : const Color(0xFF7C3AED),
          title: str(f['name']),
          sub: '${ref.tr(str(f['kind']) == 'pdf' ? 'centreOpenPdf' : 'centrePlay')} · ${fileSize(num0(f['size']).toInt())}',
          onTap: () => _openFile(post, f),
        ),
      ],
      if (str(post['link']).isNotEmpty) ...[
        const SizedBox(height: 10),
        CentreFile(
          key: const ValueKey('post-link'),
          icon: HugeIcons.strokeRoundedLink01,
          color: Fy.info,
          title: ref.tr('centreLink'),
          sub: Uri.tryParse(str(post['link']))?.host ?? str(post['link']),
          onTap: () => launchUrl(Uri.parse(str(post['link'])), mode: LaunchMode.externalApplication),
        ),
      ],
      if (may(post, 'reactions') && map(post['my']).isNotEmpty) ...[
        const SizedBox(height: 14),
        Wrap(key: const ValueKey('post-reactions'), spacing: 7, runSpacing: 7, children: [
          for (final m in marks) _React(mark: m, count: num0(reactions[m]).toInt(), on: mine == m, onTap: () => _mark('react', m)),
        ]),
      ],
    ];
  }

  Widget _composer(Map<String, dynamic> post, bool room) {
    final p = context.fy;
    if (!_canWrite(post)) {
      final banned = map(post['my'])['banned'] == true && post['comments_on'] == true;
      return Container(
        key: const ValueKey('centre-closed'),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        decoration: BoxDecoration(color: p.surface2, border: Border(top: BorderSide(color: p.border))),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Ic(HugeIcons.strokeRoundedSquareLock02, color: p.text2, size: 18),
          const SizedBox(width: 8),
          Flexible(
            child: Text(ref.tr(banned ? 'centreBanned' : room ? 'centreRoomClosed' : 'centreClosed'),
                textAlign: TextAlign.center, style: TextStyle(color: p.text2, fontSize: 13, fontWeight: FontWeight.w700)),
          ),
        ]),
      );
    }
    final slow = num0(optionsOf(post)['slow']).toInt();
    final note = [
      if (may(post, 'approval')) ref.tr('centreApprovalNote'),
      if (slow > 0)
        ref.tr('centreSlowNote', {
          'n': slow >= 3600 ? ref.tr('centreHour') : slow >= 60 ? ref.tr('centreMinutes', {'n': '${slow ~/ 60}'}) : ref.tr('centreSeconds', {'n': '$slow'})
        }),
    ].join(' · ');
    final about = _editing ?? _replyTo;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(color: p.surface, border: Border(top: BorderSide(color: p.border))),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          child: about == null
              ? const SizedBox(width: double.infinity)
              : Container(
                  key: const ValueKey('composer-about'),
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 4, 6),
                  decoration: BoxDecoration(color: Fy.primary.withValues(alpha: .08), borderRadius: BorderRadius.circular(14)),
                  child: Row(children: [
                    Ic(_editing != null ? HugeIcons.strokeRoundedEdit02 : HugeIcons.strokeRoundedArrowTurnBackward, size: 18, color: Fy.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(_editing != null ? ref.tr('centreEditing') : ref.tr('centreReplyTo', {'name': _author(about)}),
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Fy.primary, fontWeight: FontWeight.w900, fontSize: 12.5)),
                        Text(str(about['body']).isEmpty ? ref.tr('centrePhoto') : str(about['body']),
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.text2, fontSize: 12.5)),
                      ]),
                    ),
                    IconButton(
                      key: const ValueKey('composer-cancel'),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(() {
                        if (_editing != null) _text.clear();
                        _editing = _replyTo = null;
                      }),
                      icon: Icon(Icons.close_rounded, color: p.text3, size: 20),
                    ),
                  ]),
                ),
        ),
        if (note.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(note, key: const ValueKey('composer-note'), textAlign: TextAlign.center, style: TextStyle(color: p.text3, fontSize: 11.5, fontWeight: FontWeight.w700)),
          ),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          if (may(post, 'images') && _editing == null) ...[
            IconButton(
              key: const ValueKey('comment-picture'),
              tooltip: ref.tr('centreAttach'),
              style: IconButton.styleFrom(minimumSize: const Size(44, 46)),
              onPressed: _sending ? null : _attach,
              icon: Ic(HugeIcons.strokeRoundedImageAdd01, color: p.text2, size: 24),
            ),
            const SizedBox(width: 2),
          ],
          Expanded(
            child: TextField(
              key: const ValueKey('comment-field'),
              controller: _text,
              focusNode: _focus,
              minLines: 1,
              maxLines: 5,
              maxLength: 1500,
              textInputAction: TextInputAction.newline,
              decoration: InputDecoration(hintText: ref.tr(room ? 'centreWriteRoom' : 'centreWrite'), counterText: '', isDense: true),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            key: const ValueKey('comment-send'),
            style: IconButton.styleFrom(backgroundColor: Fy.primary, foregroundColor: Colors.white, minimumSize: const Size(46, 46)),
            onPressed: _sending ? null : _send,
            icon: _sending
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white))
                : Ic(_editing != null ? HugeIcons.strokeRoundedTick02 : HugeIcons.strokeRoundedSent, color: Colors.white, size: 20),
          ),
        ]),
      ]),
    );
  }

  String _author(Map<String, dynamic> c) => c['mine'] == true ? ref.tr('centreYou') : c['admin'] == true ? ref.tr('centreAdmin') : str(c['author']);
}

class _Rules extends ConsumerWidget {
  const _Rules(this.text);
  final String text;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Fy.warning.withValues(alpha: .1), borderRadius: BorderRadius.circular(16), border: Border.all(color: Fy.warning.withValues(alpha: .35))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(ref.tr('centreRules'), style: const TextStyle(color: Fy.warning, fontWeight: FontWeight.w900, fontSize: 13)),
          const SizedBox(height: 4),
          Text(text, style: TextStyle(height: 1.7, fontSize: 13.5, color: context.fy.text)),
        ]),
      );
}

class _Pinned extends ConsumerWidget {
  const _Pinned(this.c);
  final Map<String, dynamic> c;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Container(
        key: const ValueKey('room-pinned'),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(color: context.fy.surface, border: const BorderDirectional(start: BorderSide(color: Fy.primary, width: 3))),
        child: Row(children: [
          const Ic(HugeIcons.strokeRoundedPin, size: 17, color: Fy.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(ref.tr('centrePinnedMsg'), style: const TextStyle(color: Fy.primary, fontWeight: FontWeight.w900, fontSize: 11.5)),
              Text(str(c['body']).isEmpty ? ref.tr('centrePhoto') : str(c['body']), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.fy.text, fontSize: 13, height: 1.5)),
            ]),
          ),
        ]),
      );
}

class _Day extends StatelessWidget {
  const _Day(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 12),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          decoration: BoxDecoration(color: context.fy.surface2, borderRadius: BorderRadius.circular(99)),
          child: Text(text, style: TextStyle(color: context.fy.text2, fontSize: 11.5, fontWeight: FontWeight.w800)),
        ),
      );
}

class _Face extends StatelessWidget {
  const _Face({required this.name, this.admin = false, this.size = 32});
  final String name;
  final bool admin;
  final double size;
  @override
  Widget build(BuildContext context) {
    final color = admin ? Fy.primary : colorOf(name);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [color, deep(color)])),
      child: Center(
        child: admin
            ? Ic(HugeIcons.strokeRoundedMegaphone01, color: Colors.white, size: size * .5)
            : Text(name.isEmpty ? '?' : name.characters.first, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: size * .42, height: 1.2)),
      ),
    );
  }
}

class _React extends StatelessWidget {
  const _React({required this.mark, required this.count, required this.on, required this.onTap});
  final String mark;
  final int count;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      decoration: BoxDecoration(
          color: on ? Fy.primary.withValues(alpha: .15) : p.surface2, borderRadius: BorderRadius.circular(99), border: Border.all(color: on ? Fy.primary : p.border)),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: ValueKey('post-react-$mark'),
          borderRadius: BorderRadius.circular(99),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(mark, style: const TextStyle(fontSize: 17)),
              if (count > 0) ...[const SizedBox(width: 5), Text('$count', style: TextStyle(color: on ? Fy.primary : p.text2, fontWeight: FontWeight.w900, fontSize: 13))],
            ]),
          ),
        ),
      ),
    );
  }
}

/// One message: his own at the end in the brand's colour, the administration
/// marked, everybody else with a colour of his own.
class _Bubble extends ConsumerWidget {
  const _Bubble({required this.c, required this.postId, required this.first, this.quoted, required this.onLong, this.onReact, required this.onPicture});
  final Map<String, dynamic> c;
  final String postId;
  final bool first;
  final Map<String, dynamic>? quoted;
  final VoidCallback onLong, onPicture;
  final ValueChanged<String>? onReact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.fy;
    final lang = ref.watch(localeProvider);
    final admin = c['admin'] == true, mine = c['mine'] == true;
    final name = str(c['author']), body = str(c['body']);
    final file = map(c['file']);
    final reactions = map(c['reactions']);
    final fg = mine ? Colors.white : p.text;
    final soft = mine ? Colors.white.withValues(alpha: .78) : p.text3;
    const r = Radius.circular(18), sharp = Radius.circular(5);
    final shape = BorderRadiusDirectional.only(topStart: mine || !first ? r : sharp, topEnd: mine && first ? sharp : r, bottomStart: r, bottomEnd: r);
    final q = quoted;
    final bubble = GestureDetector(
      onLongPress: onLong,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 7),
        decoration: BoxDecoration(
          borderRadius: shape,
          gradient: mine ? const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Fy.primaryLight, Fy.primary]) : null,
          color: mine ? null : admin ? Color.alphaBlend(Fy.primary.withValues(alpha: p.dark ? .22 : .09), p.surface) : p.surface,
          border: mine ? null : Border.all(color: admin ? Fy.primary.withValues(alpha: .35) : p.border),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          if (!mine && first)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5, color: admin ? Fy.primary : colorOf(name))),
            ),
          if (q != null)
            Container(
              margin: const EdgeInsets.only(bottom: 6, top: 2),
              padding: const EdgeInsets.fromLTRB(9, 5, 9, 6),
              decoration: BoxDecoration(
                color: (mine ? Colors.white : p.text).withValues(alpha: mine ? .16 : .06),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(q['mine'] == true ? ref.tr('centreYou') : str(q['author']), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: mine ? Colors.white : Fy.primary, fontWeight: FontWeight.w900, fontSize: 11.5)),
                Text(str(q['body']).isEmpty ? ref.tr('centrePhoto') : str(q['body']), textDirection: dirOf(str(q['body'])), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: soft, fontSize: 12, height: 1.45)),
              ]),
            ),
          if (file.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 5, top: 2),
              child: GestureDetector(
                key: ValueKey('msg-picture-${str(c['id'])}'),
                onTap: onPicture,
                child: ClipRRect(borderRadius: BorderRadius.circular(12), child: SizedBox(width: 230, height: 180, child: CentrePicture(postId: postId, fileId: str(file['id'])))),
              ),
            ),
          if (body.isNotEmpty) Text(body, textDirection: dirOf(body), style: TextStyle(height: 1.6, fontSize: fitText(body, 14.5, min: 13, from: 200, to: 1200), color: fg)),
          const SizedBox(height: 2),
          Text(
            [chatTime(date(c['created_at']), lang), if (c['edited'] == true) ref.tr('centreEdited'), if (c['waiting'] == true) ref.tr('centreWaiting')].join(' · '),
            style: TextStyle(color: soft, fontSize: 10.5, height: 1.4),
          ),
        ]),
      ),
    );
    return Padding(
      padding: EdgeInsets.only(top: first ? 9 : 3),
      child: Row(mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start, crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (!mine) ...[if (first) _Face(name: name, admin: admin) else const SizedBox(width: 32), const SizedBox(width: 8)],
        Flexible(
          child: Padding(
            padding: EdgeInsetsDirectional.only(start: mine ? 46 : 0, end: mine ? 0 : 30),
            child: Column(crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
              bubble,
              if (reactions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Wrap(spacing: 4, runSpacing: 4, children: [
                    for (final e in reactions.entries)
                      GestureDetector(
                        key: ValueKey('msg-react-${str(c['id'])}-${e.key}'),
                        onTap: onReact == null ? null : () => onReact!(e.key),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: str(c['my_react']) == e.key ? Fy.primary.withValues(alpha: .16) : p.surface2,
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(color: str(c['my_react']) == e.key ? Fy.primary : p.border),
                          ),
                          child: Text('${e.key} ${num0(e.value).toInt()}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: p.text2)),
                        ),
                      ),
                  ]),
                ),
            ]),
          ),
        ),
      ]),
    );
  }
}
