import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' as intl;

import '../../../../core/localization/app_localizations.dart';
import '../../../../core/responsive/r_api.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../employees/presentation/providers/employee_providers.dart';
import '../providers/business_sync_provider.dart';

/// A device that has not received the store's live copy yet (a new device of
/// the merchant, or a new employee, while the merchant's devices are
/// offline).
///
/// Owner 22-12: the notice was a large amber box. It is now a slim card with
/// a faint moving line on its top edge — seen, never shouting — and it says
/// one of two things: the store was opened from its last copy on FYONA
/// SERVER (work goes on; what is newer arrives by itself), or the data is on
/// its way. It goes away by itself the moment the live copy lands.
class StoreCopyWaiting extends ConsumerWidget {
  const StoreCopyWaiting({super.key, this.desk = false});

  /// Inside the computer's frame (its own margins and key).
  final bool desk;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(businessSyncWaitingCopyProvider)) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final employee = ref.watch(employeeWorkspaceCompanyProvider) != null;
    final copy = ref.watch(businessSyncCloudCopyProvider);
    final String title, body;
    if (copy != null) {
      final local = copy.toLocal();
      final lang = Localizations.maybeLocaleOf(context)?.languageCode ?? 'ar';
      final when = '\u2068${intl.DateFormat('d/M/yyyy', 'en').format(local)}\u2069 — '
          '\u2068${intl.DateFormat('h:mm', 'en').format(local)}\u2069 '
          '${lang == 'en' ? (local.hour < 12 ? 'AM' : 'PM') : (local.hour < 12 ? 'ص' : 'م')}';
      title = l10n.translate('storeCopyCloudTitle');
      body = l10n.translate('storeCopyCloudBody').replaceAll('{when}', when);
    } else {
      title = l10n.translate(employee ? 'storeCopyWaitingEmployeeTitle' : 'storeCopyWaitingTitle');
      body = l10n.translate(employee ? 'storeCopyWaitingEmployeeBody' : 'storeCopyWaitingBody');
    }
    final tone = copy != null ? AppColors.primary : AppColors.textSecondary;
    return Container(
      key: ValueKey(desk ? 'desk-waiting-copy' : 'store-copy-waiting'),
      width: double.infinity,
      margin: desk ? const EdgeInsets.fromLTRB(14, 2, 14, 6) : const EdgeInsets.fromLTRB(16, 0, 16, 10),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border.withAlpha(150), width: 0.8),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Barely there: a hairline that moves while the live copy is awaited.
          SizedBox(
            height: 2,
            child: LinearProgressIndicator(
              key: const ValueKey('store-copy-line'),
              minHeight: 2,
              backgroundColor: Colors.transparent,
              color: tone.withAlpha(70),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 9),
            child: Row(
              children: [
                Icon(
                  copy != null ? Icons.cloud_done_outlined : Icons.cloud_sync_outlined,
                  size: 18,
                  color: tone.withAlpha(210),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: R.fontSize(context, 12.5),
                          fontWeight: FontWeight.w800,
                          height: 1.35,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        body,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: R.fontSize(context, 11),
                          height: 1.45,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
