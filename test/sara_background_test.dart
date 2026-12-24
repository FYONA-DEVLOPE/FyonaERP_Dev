import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:fyona_flutter/features/ai/domain/agent/chat_persistence.dart';

/// Sara background continuation: leaving the chat must never stall a task.
///
/// Root cause proven below: WidgetRef dies with dispose (ref.read throws),
/// so the async tail may only use send-time snapshots + static persistence.
/// The round-trip test proves the mechanism the fix relies on: appends made
/// while "away" are all present, in order, when the user returns.

class _FakePathProvider extends PathProviderPlatform {
  final Directory dir;
  _FakePathProvider(this.dir);
  @override
  Future<String?> getApplicationDocumentsPath() async => dir.path;
  @override
  Future<String?> getTemporaryPath() async => dir.path;
  @override
  Future<String?> getApplicationSupportPath() async => dir.path;
}
void main() {
  testWidgets('ref.read after dispose throws (capture-before-await required)',
      (tester) async {
    final prov = Provider((ref) => 42);
    late WidgetRef captured;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(home: Consumer(builder: (c, ref, _) {
          captured = ref;
          return const SizedBox();
        })),
      ),
    );
    expect(captured.read(prov), 42);
    // User leaves the chat -> consumer disposed.
    await tester.pumpWidget(const ProviderScope(child: MaterialApp(home: SizedBox())));
    var threw = false;
    try {
      captured.read(prov);
    } catch (_) {
      threw = true;
    }
    expect(threw, isTrue,
        reason: 'background continuations must capture values before dispose');
  });

  test('background appends (reply + confirmation + error) survive reload in order',
      () async {
    final tmp = await Directory.systemTemp.createTemp('sara_bg');
    PathProviderPlatform.instance = _FakePathProvider(tmp);
    const key = 'u1_personal';
    await ChatPersistence.instance.appendMessage(
        key, ChatPersistMessage(id: 'resp_1', text: 'main reply', role: 'assistant', time: DateTime.now()));
    await ChatPersistence.instance.appendMessage(
        key, ChatPersistMessage(id: 'confirm_1', text: 'confirm?', role: 'assistant', time: DateTime.now()));
    await ChatPersistence.instance.appendMessage(
        key, ChatPersistMessage(id: 'err_1', text: 'failed, retry', role: 'assistant', time: DateTime.now()));
    final loaded = await ChatPersistence.instance.loadMessages(key);
    expect(loaded.map((m) => m.text).toList(),
        ['main reply', 'confirm?', 'failed, retry']);
    await tmp.delete(recursive: true);
  });
  test('a turn outlives its screen: «working» while Sara answers, the reply announced to the screen that opens meanwhile (owner 24-12)',
      () async {
    final tmp = await Directory.systemTemp.createTemp('sara_turn');
    PathProviderPlatform.instance = _FakePathProvider(tmp);
    const key = 'u2_business';
    final p = ChatPersistence.instance;
    final heard = <String>[];
    final sub = p.changes.listen(heard.add);
    expect(p.working(key), isFalse);
    p.begin(key); // he sends, then leaves the chat
    expect(p.working(key), isTrue, reason: 'a screen opened now shows her as still answering');
    p.begin(key); // a second message sent before the first is answered
    await p.appendMessage(key, ChatPersistMessage(id: 'a1', text: 'first answer', role: 'assistant', time: DateTime.now()));
    p.end(key);
    expect(p.working(key), isTrue, reason: 'one turn is still running');
    await p.appendMessage(key, ChatPersistMessage(id: 'a2', text: 'second answer', role: 'assistant', time: DateTime.now()));
    p.end(key);
    await Future<void>.delayed(Duration.zero);
    expect(p.working(key), isFalse);
    expect(heard.where((k) => k == key).length, greaterThanOrEqualTo(2), reason: 'each finished turn tells the open screen to read again');
    // what he reads on return is exactly what was written, in order — it never changes
    final back = await p.loadMessages(key);
    expect(back.map((m) => m.text).toList(), ['first answer', 'second answer']);
    expect((await p.loadMessages(key)).map((m) => m.id).toList(), ['a1', 'a2']);
    // the turn's own screen still open: nothing to announce
    final before = heard.length;
    p.begin(key);
    p.end(key, announce: false);
    await Future<void>.delayed(Duration.zero);
    expect(heard.length, before);
    await sub.cancel();
    await tmp.delete(recursive: true);
  });
}
