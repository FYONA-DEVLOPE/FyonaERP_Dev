// Owner 16-12b: a bank receipt sent with a marketer code must carry the code
// to the server (it was lost on the background upload path).
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/features/subscription/di/subscription_providers.dart';
import 'package:fyona_flutter/features/subscription/domain/services/subscription_service.dart';
import 'package:fyona_flutter/features/subscription/presentation/providers/subscription_providers.dart';

class _FakeService extends Fake implements SubscriptionServiceImpl {
  String? sentCode = 'not-called';

  @override
  Future<Map<String, dynamic>> subscribe(int planId,
      {String? period,
      String? currency,
      double? amount,
      Uint8List? proofImage,
      String? proofFileName,
      List<Map<String, dynamic>>? proofFiles,
      String? partnerCode}) async {
    sentCode = partnerCode;
    return {'id': 'r1'};
  }
}

void main() {
  for (final code in ['FY32VUE6', null]) {
    test('receipt upload sends marketer code: $code', () async {
      final fake = _FakeService();
      final c = ProviderContainer(overrides: [subscriptionServiceProvider.overrideWithValue(fake)]);
      addTearDown(c.dispose);
      final ok = await c.read(receiptUploadProvider.notifier).run(PendingReceiptSubmission(
            planId: 3,
            period: 'yearly',
            currency: 'USD',
            amount: 12.99,
            proofFiles: const [],
            partnerCode: code,
          ));
      expect(ok, isTrue);
      expect(fake.sentCode, code);
    });
  }
}
