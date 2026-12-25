import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/privacy/ai_consent.dart';
import 'package:fyona_flutter/features/ai/domain/services/ai_service.dart' show saraGivenName;
import 'package:shared_preferences/shared_preferences.dart';

/// Records what actually leaves the device.
class _Sent extends Interceptor {
  final paths = <String>[];
  @override
  void onRequest(RequestOptions o, RequestInterceptorHandler h) {
    paths.add(o.path);
    h.resolve(Response(requestOptions: o, statusCode: 200, data: {}));
  }
}

void main() {
  late Dio dio;
  late _Sent sent;
  var asked = 0;

  setUp(() {
    AiConsent.requiredOverride = true; // the rule on every platform
    SharedPreferences.setMockInitialValues({});
    sent = _Sent();
    dio = Dio(BaseOptions(baseUrl: 'https://x.test'))
      ..interceptors.addAll([AiConsent.interceptor(), sent]);
    asked = 0;
  });
  tearDown(() {
    AiConsent.askOverride = null;
    AiConsent.requiredOverride = null;
  });

  test('declined: nothing reaches the AI, and the user is asked again next time', () async {
    AiConsent.askOverride = () async { asked++; return false; };
    for (final p in ['/ai/query', '/business-sara/query', '/inventory/falcon/analyze', '/inventory/falcon/chat']) {
      await expectLater(dio.post(p), throwsA(isA<DioException>().having((e) => e.error, 'error', 'ai_consent_declined')));
    }
    expect(sent.paths, isEmpty);
    expect(asked, 4);
    expect(await AiConsent.granted(), isFalse);
  });

  test('accepted once: remembered, later AI calls go straight through', () async {
    AiConsent.askOverride = () async { asked++; return true; };
    await Future.wait([dio.post('/ai/query'), dio.post('/business-sara/continue')]);
    await dio.post('/ai/import-mapping');
    expect(sent.paths, ['/ai/query', '/business-sara/continue', '/ai/import-mapping']);
    expect(asked, 1, reason: 'concurrent calls share one dialog');
    expect(await AiConsent.granted(), isTrue);
    // Withdrawn from Profile: asked again.
    await AiConsent.setGranted(false);
    AiConsent.askOverride = () async { asked++; return false; };
    await expectLater(dio.post('/ai/query'), throwsA(isA<DioException>()));
    expect(asked, 2);
  });

  test('other requests never ask', () async {
    AiConsent.askOverride = () async { asked++; return false; };
    await dio.get('/personal/summary');
    await dio.post('/sales');
    expect(asked, 0);
    expect(sent.paths, ['/personal/summary', '/sales']);
  });

  test('taken back from the settings: nothing more is sent, and Sara asks again', () async {
    AiConsent.askOverride = () async { asked++; return true; };
    await dio.post('/ai/query');
    expect(await AiConsent.granted(), isTrue);
    var told = 0;
    void heard() => told++;
    AiConsent.changes.addListener(heard);
    await AiConsent.withdraw();
    AiConsent.changes.removeListener(heard);
    expect(told, 1, reason: 'the open screens are told');
    expect(await AiConsent.granted(), isFalse);
    AiConsent.askOverride = () async { asked++; return false; };
    await expectLater(dio.post('/business-sara/query'), throwsA(isA<DioException>()));
    await expectLater(dio.post('/ai/query-attachment'), throwsA(isA<DioException>()));
    expect(sent.paths, ['/ai/query'], reason: 'only what was sent while allowed');
    // the rest of the app is untouched by the refusal
    await dio.get('/personal/summary');
    expect(sent.paths.last, '/personal/summary');
  });

  test('the rule (owner 25-12): every platform asks — Android, iPhone and the computer', () {
    AiConsent.requiredOverride = null;
    // Other suites drive Sara through the network without a consent step.
    expect(AiConsent.required, isFalse, reason: 'open under flutter test unless a test turns it on');
    AiConsent.requiredOverride = true;
    for (final platform in [TargetPlatform.android, TargetPlatform.iOS, TargetPlatform.windows]) {
      debugDefaultTargetPlatformOverride = platform;
      expect(AiConsent.required, isTrue, reason: '$platform');
    }
    debugDefaultTargetPlatformOverride = null;
  });

  test('only the given name travels with a question', () {
    expect(saraGivenName('أحمد علي محمد الصلاحي'), 'أحمد');
    expect(saraGivenName('  عبد الله سالم '), 'عبد الله');
    expect(saraGivenName('أبو بكر'), 'أبو بكر');
    expect(saraGivenName('Sara Smith'), 'Sara');
    expect(saraGivenName(null), '');
    expect(saraGivenName('   '), '');
  });
}
