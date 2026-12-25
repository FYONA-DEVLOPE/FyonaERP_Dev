import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import 'sara_drawings.dart';
import 'sara_shots.dart';

/// Sara's reply, drawn (owner 23-12-2026: «ترتيب النصوص بشكل رسومي وواضح»).
///
/// The server sends a small layout — nothing else is understood:
///   `## title` · `- point` · `1. step` · `| cell | cell |` rows · `**bold**`
///   · `:::kind title` drawings (bars, donut, line, steps, cards, progress).
/// Anything else is an ordinary paragraph, so a plain reply looks as before.

sealed class SaraBlock {
  const SaraBlock();
}

class SaraTitle extends SaraBlock {
  const SaraTitle(this.text);
  final String text;
}

class SaraParagraph extends SaraBlock {
  const SaraParagraph(this.text);
  final String text;
}

class SaraPoint extends SaraBlock {
  const SaraPoint(this.text, {this.number});
  final String text;
  final String? number;
}

class SaraTable extends SaraBlock {
  const SaraTable(this.head, this.rows);
  final List<String>? head;
  final List<List<String>> rows;
}

/// A drawing: `:::kind title`, table rows, `:::` (see sara_drawings.dart).
class SaraDraw extends SaraBlock {
  const SaraDraw(this.kind, this.title, this.rows);
  final String kind;
  final String title;
  final List<List<String>> rows;
}

final _draw = RegExp(r'^:{3,}\s*([A-Za-z]+)?\s*(.*)$');
final _title = RegExp(r'^#{1,4}\s*(.+?)\s*#*$');
final _point = RegExp(r'^[-*•]\s+(.+)$');
final _step = RegExp(r'^(\d{1,2})[.)\-]\s+(.+)$');
final _rule = RegExp(r'^:?-{2,}:?$');

List<String>? _cells(String line) {
  final raw = line.trim();
  if (raw.length < 3 || !raw.startsWith('|') || !raw.endsWith('|')) return null;
  return raw.substring(1, raw.length - 1).split('|').map((c) => c.trim()).toList();
}

/// The reply as blocks, in order.
List<SaraBlock> saraBlocks(String text) {
  final blocks = <SaraBlock>[];
  final lines = text.replaceAll('\r\n', '\n').split('\n');
  var i = 0;
  while (i < lines.length) {
    final line = lines[i].trim();
    if (line.isEmpty) { i++; continue; }
    final d = _draw.firstMatch(line);
    if (d != null) {
      i++;
      final kind = (d[1] ?? '').toLowerCase();
      if (kind.isEmpty) continue; // a stray closing mark
      final rows = <List<String>>[];
      while (i < lines.length) {
        final raw = lines[i].trim();
        if (raw.isEmpty) { i++; continue; }
        final c = _cells(raw);
        if (c == null) break;
        if (!c.every((x) => _rule.hasMatch(x.isEmpty ? '--' : x))) rows.add(c);
        i++;
      }
      if (i < lines.length && RegExp(r'^:{3,}\s*$').hasMatch(lines[i].trim())) i++;
      final title = _bare(d[2] ?? '');
      if (rows.isEmpty) {
        if (title.isNotEmpty) blocks.add(SaraTitle(title));
      } else if (saraDrawingKinds.contains(kind)) {
        blocks.add(SaraDraw(kind, title, rows));
      } else {
        if (title.isNotEmpty) blocks.add(SaraTitle(title));
        blocks.add(SaraTable(null, rows));
      }
      continue;
    }
    final cells = _cells(line);
    if (cells != null) {
      final rows = <List<String>>[];
      var ruled = false;
      while (i < lines.length) {
        final c = _cells(lines[i]);
        if (c == null) break;
        if (c.every((x) => _rule.hasMatch(x.isEmpty ? '--' : x))) {
          ruled = ruled || rows.length == 1;
        } else {
          rows.add(c);
        }
        i++;
      }
      if (rows.isEmpty) continue;
      // The first row is the heading when it is ruled off, or when it holds
      // no figure while the rows under it do.
      final first = rows.first.join(' ');
      final headed = rows.length > 1 && (ruled || !RegExp(r'\d').hasMatch(first));
      blocks.add(SaraTable(headed ? rows.first : null, headed ? rows.sublist(1) : rows));
      continue;
    }
    final t = _title.firstMatch(line);
    if (t != null && line.startsWith('#')) { blocks.add(SaraTitle(_bare(t[1]!))); i++; continue; }
    // A whole line in bold is a title too.
    if (line.startsWith('**') && line.endsWith('**') && line.length > 4 && !line.substring(2, line.length - 2).contains('**')) {
      blocks.add(SaraTitle(line.substring(2, line.length - 2).replaceAll(RegExp(r'[:：]\s*$'), ''))); i++; continue;
    }
    final s = _step.firstMatch(line);
    if (s != null) { blocks.add(SaraPoint(s[2]!, number: s[1])); i++; continue; }
    final p = _point.firstMatch(line);
    if (p != null) { blocks.add(SaraPoint(p[1]!)); i++; continue; }
    blocks.add(SaraParagraph(line));
    i++;
  }
  return blocks;
}

String _bare(String s) => s.replaceAll('**', '').trim();

/// The same reply without its layout marks: what is revealed word by word,
/// copied, and read aloud.
String saraPlainText(String text) {
  final out = <String>[];
  for (final b in saraBlocks(text)) {
    switch (b) {
      case SaraTitle(:final text): out.add(text);
      case SaraParagraph(:final text): out.add(_bare(text));
      case SaraPoint(:final text, :final number): out.add('${number == null ? '•' : '$number.'} ${_bare(text)}');
      case SaraDraw(:final kind, :final title, :final rows):
        if (title.isNotEmpty) out.add(title);
        if (kind == 'screen') {
          // | picture | button | words |: a person reads the words only.
          for (final r in rows) {
            final words = r.length > 2 && r[2].isNotEmpty ? r[2] : (r.length > 1 ? r[1] : '');
            if (words.isNotEmpty) out.add(_bare(words));
          }
          continue;
        }
        for (final r in rows) {
          final c = r.where((x) => x.isNotEmpty).map(_bare).toList();
          if (c.isEmpty) continue;
          out.add('• ${c.first}${c.length > 1 ? ': ${c.sublist(1).join(' — ')}' : ''}');
        }
      case SaraTable(:final rows):
        for (final r in rows) {
          final c = r.where((x) => x.isNotEmpty).map(_bare).toList();
          if (c.isEmpty) continue;
          out.add('• ${c.first}${c.length > 1 ? ': ${c.sublist(1).join(' — ')}' : ''}');
        }
    }
  }
  return out.join('\n');
}

/// True when the reply carries any layout worth drawing.
bool saraHasLayout(String text) =>
    saraBlocks(text).any((b) => b is! SaraParagraph) || text.contains('**');

List<InlineSpan> _inline(String text, TextStyle style) {
  final spans = <InlineSpan>[];
  final parts = text.split('**');
  for (var i = 0; i < parts.length; i++) {
    if (parts[i].isEmpty) continue;
    // An unpaired mark leaves the text as it is.
    final bold = i.isOdd && i < parts.length - 1;
    spans.add(TextSpan(text: parts[i], style: bold
        ? style.copyWith(fontWeight: FontWeight.w800, color: style.color?.withAlpha(255))
        : null));
  }
  return spans;
}

class SaraRichText extends StatelessWidget {
  const SaraRichText({super.key, required this.text, required this.style, required this.direction});
  final String text;
  final TextStyle style;
  final TextDirection direction;

  @override
  Widget build(BuildContext context) {
    final blocks = saraBlocks(text);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = dark ? const Color(0xFFF0A7B5) : AppColors.primary;
    final ink = style.color ?? Theme.of(context).colorScheme.onSurface;
    final line = ink.withAlpha(dark ? 38 : 26);
    final children = <Widget>[];
    for (var i = 0; i < blocks.length; i++) {
      final b = blocks[i];
      final first = i == 0;
      switch (b) {
        case SaraTitle(:final text):
          children.add(Padding(
            // A heading the eye finds at once, in both themes: Sara's tone,
            // heavier and a step larger, with air above it.
            padding: EdgeInsets.only(top: first ? 0 : 14, bottom: 5),
            child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              Container(width: 3.5, height: 17, decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(2))),
              const SizedBox(width: 8),
              Expanded(child: Text(text, textDirection: direction,
                  style: style.copyWith(color: accent, fontWeight: FontWeight.w800, fontSize: (style.fontSize ?? 14.5) + 1.5, height: 1.45))),
            ]),
          ));
        case SaraParagraph(:final text):
          children.add(Padding(
            padding: EdgeInsets.only(top: first ? 0 : 7),
            child: Text.rich(TextSpan(children: _inline(text, style)), textDirection: direction, style: style),
          ));
        case SaraPoint(:final text, :final number):
          children.add(Padding(
            padding: EdgeInsets.only(top: first ? 0 : 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: number == null ? 14 : 20, child: Padding(
                padding: EdgeInsets.only(top: number == null ? (style.fontSize ?? 14.5) * .62 : 0),
                child: number == null
                    ? Align(alignment: AlignmentDirectional.centerStart,
                        child: Container(width: 5, height: 5, decoration: BoxDecoration(color: accent, shape: BoxShape.circle)))
                    : Text('$number.', style: style.copyWith(fontWeight: FontWeight.w800, color: accent)),
              )),
              Expanded(child: Text.rich(TextSpan(children: _inline(text, style)), textDirection: direction, style: style)),
            ]),
          ));
        case SaraDraw(:final kind, :final title, :final rows):
          children.add(Padding(
            padding: EdgeInsets.only(top: first ? 0 : 8, bottom: 4),
            child: kind == 'screen'
                ? Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    for (final (n, r) in rows.indexed)
                      Padding(
                        padding: EdgeInsets.only(top: n == 0 ? 0 : 12),
                        child: SaraShotView(id: r.first, spot: r.length > 1 ? _bare(r[1]) : '', text: r.length > 2 ? _bare(r[2]) : '',
                            style: style, direction: direction),
                      ),
                  ])
                : SaraDrawing(kind: kind, title: title, rows: rows, style: style, direction: direction),
          ));
        case SaraTable(:final head, :final rows):
          children.add(Padding(
            padding: EdgeInsets.only(top: first ? 0 : 8, bottom: 4),
            child: _TableCard(head: head, rows: rows, style: style, direction: direction,
                line: line, accent: accent, tint: accent.withAlpha(dark ? 30 : 16)),
          ));
      }
    }
    return Directionality(
      textDirection: direction,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: children),
    );
  }
}

class _TableCard extends StatelessWidget {
  const _TableCard({required this.head, required this.rows, required this.style, required this.direction,
    required this.line, required this.accent, required this.tint});
  final List<String>? head;
  final List<List<String>> rows;
  final TextStyle style;
  final TextDirection direction;
  final Color line, accent, tint;

  Widget _row(List<String> cells, {required bool heading, required bool last, required int columns}) {
    final small = style.copyWith(fontSize: (style.fontSize ?? 14.5) - 1, height: 1.5);
    return Container(
      decoration: BoxDecoration(
        color: heading ? tint : null,
        border: last ? null : Border(bottom: BorderSide(color: line, width: .7)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (var c = 0; c < columns; c++) ...[
          if (c > 0) const SizedBox(width: 10),
          Expanded(
            flex: c == 0 ? 5 : 4,
            child: Text.rich(
              TextSpan(children: _inline(c < cells.length ? cells[c] : '', small)),
              textDirection: direction,
              textAlign: c == 0 ? TextAlign.start : TextAlign.end,
              style: small.copyWith(
                fontWeight: heading ? FontWeight.w800 : (c == 0 ? FontWeight.w600 : FontWeight.w700),
                color: heading ? accent : null,
              ),
            ),
          ),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final columns = [if (head != null) head!.length, ...rows.map((r) => r.length)].fold<int>(1, (a, b) => b > a ? b : a).clamp(1, 4);
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: DecoratedBox(
        decoration: BoxDecoration(border: Border.all(color: line, width: .8), borderRadius: BorderRadius.circular(12)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (head != null) _row(head!, heading: true, last: false, columns: columns),
          for (var r = 0; r < rows.length; r++) _row(rows[r], heading: false, last: r == rows.length - 1, columns: columns),
        ]),
      ),
    );
  }
}
