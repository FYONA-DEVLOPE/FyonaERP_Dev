import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../ai/presentation/widgets/sara_rich_text.dart';

/// The Falcon's report as the server's exact engine composes it (owner
/// 26-12-2026: short, drawn, ordered): each card names its kind, and its body
/// uses the marks the app already draws for Sara. A kind this version does
/// not know is shown as its text, never dropped.
class FalconReportCard extends StatelessWidget {
  const FalconReportCard({super.key, required this.card, this.onAsk});
  final Map<String, dynamic> card;

  /// Asks the Falcon about the product of a decision.
  final ValueChanged<String>? onAsk;

  @override
  Widget build(BuildContext context) {
    final body = '${card['body'] ?? ''}';
    final title = '${card['title'] ?? ''}';
    final direction = Directionality.of(context);
    final style = TextStyle(
      fontFamily: 'Cairo', fontSize: 13, height: 1.6, color: AppColors.textPrimary);
    if (card['kind'] == 'basis') {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Text(body, style: style.copyWith(fontSize: 11.5, color: AppColors.textSecondary)),
      );
    }
    final rich = SaraRichText(text: body, style: style, direction: direction);
    // A drawing carries its own frame.
    if (title.isEmpty && card['items'] is! List) return rich;
    final (icon, color) = switch (card['kind']) {
      'decisions' => (Icons.bolt_rounded, AppColors.primary),
      'season' => (Icons.event_rounded, AppColors.info),
      _ => (Icons.inventory_2_rounded, AppColors.textSecondary),
    };
    final chip = '${card['chip'] ?? ''}';
    final link = '${card['link'] ?? ''}';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(title, style: style.copyWith(fontWeight: FontWeight.w800))),
          if (chip.isNotEmpty) ...[
            const SizedBox(width: 8),
            Flexible(child: _Chip(chip, color)),
          ],
        ]),
        const SizedBox(height: 8),
        if (card['items'] is List)
          for (final (i, item) in (card['items'] as List).whereType<Map>().indexed)
            _Decision(item: item, first: i == 0, style: style, onAsk: onAsk)
        else
          rich,
        if (link.startsWith('https://'))
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const Key('falcon-source'),
              onPressed: () => launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.open_in_new_rounded, size: 15),
              label: Text(direction == TextDirection.rtl ? 'افتح المصدر' : 'Open the source',
                  style: const TextStyle(fontFamily: 'Cairo', fontSize: 12)),
            ),
          ),
      ]),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.text, this.color);
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(color: color.withAlpha(24), borderRadius: BorderRadius.circular(20)),
        child: Text(text, style: TextStyle(
            fontFamily: 'Cairo', fontSize: 11.5, height: 1.4, fontWeight: FontWeight.w800, color: color)),
      );
}

/// One decision: the product, what to do, and the money it is about.
class _Decision extends StatelessWidget {
  const _Decision({required this.item, required this.first, required this.style, this.onAsk});
  final Map item;
  final bool first;
  final TextStyle style;
  final ValueChanged<String>? onAsk;

  @override
  Widget build(BuildContext context) {
    final color = item['tone'] == 'danger' ? AppColors.danger : AppColors.warning;
    final icon = switch (item['kind']) {
      'reorder_out' || 'reorder_low' => Icons.add_shopping_cart_rounded,
      'price_loss' || 'sold_loss' => Icons.trending_down_rounded,
      'expiring' || 'expired' => Icons.event_busy_rounded,
      'dead' => Icons.pause_circle_outline_rounded,
      _ => Icons.layers_rounded,
    };
    final title = '${item['title'] ?? ''}', chip = '${item['chip'] ?? ''}';
    return InkWell(
      onTap: onAsk == null ? null : () => onAsk!(title),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
        decoration: BoxDecoration(
          border: first ? null : Border(top: BorderSide(color: AppColors.border.withAlpha(120)))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 32, height: 32,
            decoration: BoxDecoration(color: color.withAlpha(26), borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, size: 17, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: style.copyWith(fontWeight: FontWeight.w800, height: 1.5)),
              Text('${item['text'] ?? ''}', style: style.copyWith(fontSize: 12.5)),
              if (chip.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 5), child: _Chip(chip, color)),
            ]),
          ),
        ]),
      ),
    );
  }
}
