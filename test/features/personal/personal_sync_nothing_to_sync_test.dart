import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/database/database_helper.dart';
import 'package:fyona_flutter/core/desktop/desktop_edition.dart';
import 'package:fyona_flutter/core/experience/experience_monitor.dart';
import 'package:fyona_flutter/core/network/dio_provider.dart';
import 'package:fyona_flutter/core/services/sync_engine.dart';
import 'package:fyona_flutter/features/personal/data/ledger/personal_ledger.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../support/personal_ledger_test_support.dart';

/// Monitoring centre #67/#68 (19-12): on a computer the Personal section
/// does not exist and its store never opens, yet its queue ran every 30 s
/// and reported «sync failed» each time; the same on the sign-in screen.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    try {
      await DatabaseHelper.close();
    } catch (_) {}
    await resetPersonalLedger();
    ExperienceMonitor.I.reset();
  });
  tearDown(() {
    DesktopEdition.debugOverride = null;
    personalLedgerTestKeys.failReads = false;
    PersonalLedger.fallbackOwner = 'test-device';
    ExperienceMonitor.I.reset();
  });

  List<dynamic> syncFails() => ((ExperienceMonitor.I.summary()?['problems'] as List?) ?? const [])
      .where((p) => (p as Map)['kind'] == 'sync_fail')
      .toList();

  Future<void> cycle() async {
    final container = ProviderContainer(
        overrides: [apiClientProvider.overrideWithValue(ApiClient(dio: Dio()))]);
    final engine = container.read(syncEngineProvider);
    try {
      await engine.init();
      await engine.processQueue();
      await engine.processQueue();
    } finally {
      engine.dispose();
      container.dispose();
    }
  }

  test('a store that cannot open is a failed sync on a phone (the report stays honest)', () async {
    personalLedgerTestKeys.failReads = true;
    await cycle();
    expect(syncFails(), isNotEmpty);
  });

  test('computer edition: the Personal queue does not run, nothing is reported', () async {
    DesktopEdition.debugOverride = true;
    personalLedgerTestKeys.failReads = true; // as on Windows: the store never opens
    await cycle();
    expect(syncFails(), isEmpty);
    expect(PersonalLedger.lastError, isNull, reason: 'the store was not even asked');
  });

  test('before sign-in there is no queue to send: nothing is reported', () async {
    PersonalLedger.fallbackOwner = null; // a real device: no user selected yet
    await cycle();
    expect(PersonalLedger.owner, isNull);
    expect(syncFails(), isEmpty);
  });
}
