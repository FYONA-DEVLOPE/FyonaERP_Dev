import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../../core/responsive/r_api.dart';
import '../../../employees/presentation/providers/employee_providers.dart';
import '../providers/business_sync_provider.dart';

/// Phone (owner 21-12): an employee accepted the merchant's invitation while
/// the merchant's phone was offline. The store's data lives on the
/// merchant's devices, so nothing had arrived yet — and the home said «لا
/// توجد حسابات بنكية — أضف حساباً» as if the store were empty. While the
/// store's copy is on its way the home says so, and what to expect; it goes
/// away by itself the moment the copy lands (the computer has had its own
/// notice since 13-12).
class StoreCopyWaiting extends ConsumerWidget {
  const StoreCopyWaiting({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(businessSyncWaitingCopyProvider)) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final employee = ref.watch(employeeWorkspaceCompanyProvider) != null;
    return Container(
      key: const ValueKey('store-copy-waiting'),
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF4E0),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2B45C)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 3),
            child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2.2, color: Color(0xFF8A5A00)),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.translate(employee ? 'storeCopyWaitingEmployeeTitle' : 'storeCopyWaitingTitle'),
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: R.fontSize(context, 13.5),
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFF5C3B00),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  l10n.translate(employee ? 'storeCopyWaitingEmployeeBody' : 'storeCopyWaitingBody'),
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: R.fontSize(context, 12),
                    height: 1.55,
                    color: const Color(0xFF6B4A12),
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
