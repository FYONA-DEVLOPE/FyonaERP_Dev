import 'package:flutter/material.dart';

import '../../../../core/responsive/r_api.dart';
import '../../../../core/theme/app_colors.dart';

/// One group of the profile page: its name as a row, its buttons under it
/// only while it is open. What is inside keeps its own look.
class ProfileFold extends StatelessWidget {
  const ProfileFold({super.key, required this.title, required this.icon, required this.open, required this.onTap, required this.child});
  final String title;
  final IconData icon;
  final bool open;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.of(context).disableAnimations;
    final time = still ? Duration.zero : const Duration(milliseconds: 300);
    const curve = Curves.easeInOutCubic;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(
        button: true,
        expanded: open,
        child: AnimatedContainer(
          duration: time,
          curve: curve,
          decoration: BoxDecoration(
            color: open ? AppColors.primary.withAlpha(18) : AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: open ? AppColors.primary.withAlpha(110) : AppColors.border.withAlpha(120)),
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                child: Row(children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(color: AppColors.primary.withAlpha(open ? 34 : 18), borderRadius: BorderRadius.circular(11)),
                    child: Icon(icon, size: 19, color: AppColors.primary),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontFamily: 'Cairo', fontSize: R.fontSize(context, 14.5), fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                  ),
                  AnimatedRotation(
                    turns: open ? .5 : 0,
                    duration: time,
                    curve: curve,
                    child: Icon(Icons.keyboard_arrow_down_rounded, size: 24, color: open ? AppColors.primary : AppColors.textSecondary),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
      ClipRect(
        child: AnimatedSize(
          duration: time,
          curve: curve,
          alignment: Alignment.topCenter,
          child: open
              ? TweenAnimationBuilder<double>(
                  tween: Tween(begin: still ? 1 : 0, end: 1),
                  duration: time,
                  curve: Curves.easeOut,
                  builder: (_, v, inner) => Opacity(opacity: v, child: inner),
                  child: Padding(padding: const EdgeInsets.only(top: 10), child: child),
                )
              : const SizedBox(width: double.infinity),
        ),
      ),
    ]);
  }
}
