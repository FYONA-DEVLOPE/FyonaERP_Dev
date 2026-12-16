import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api.dart';
import 'prefs.dart';
import 'push.dart';

enum Stage { loading, signedOut, pending, rejected, suspended, approved }

class SessionState {
  const SessionState(this.stage, {this.me = const {}, this.offline = false, this.message});
  final Stage stage;

  /// GET /partners/me (partner, balances, counts, unread, settings).
  final Map<String, dynamic> me;
  final bool offline;
  final String? message;

  Map<String, dynamic> get partner => Map<String, dynamic>.from((me['partner'] as Map?) ?? const {});
}

class Session extends StateNotifier<SessionState> {
  Session(this.ref) : super(const SessionState(Stage.loading)) {
    ref.read(apiProvider).onSessionLost = (e) {
      Prefs.clearCache();
      state = SessionState(Stage.signedOut, message: e.message);
    };
    _start();
  }

  /// A fixed session (screen tests).
  @visibleForTesting
  Session.fixed(this.ref, SessionState s) : super(s);
  final Ref ref;
  Api get _api => ref.read(apiProvider);

  Future<void> _start() async {
    if (!await _api.hasSession) {
      state = const SessionState(Stage.signedOut);
      return;
    }
    final cached = Prefs.cached('me');
    if (cached != null) state = SessionState(_stageOf(cached), me: cached, offline: true);
    try {
      await _api.refresh();
      await reload();
      Push.instance.register(ref);
    } on ApiError catch (e) {
      if (cached == null) state = SessionState(Stage.signedOut, message: e.offline ? null : e.message);
    }
  }

  static Stage _stageOf(Map<String, dynamic> me) => switch ((me['partner'] as Map?)?['status']) {
        'approved' => Stage.approved,
        'rejected' => Stage.rejected,
        'suspended' => Stage.suspended,
        _ => Stage.pending,
      };

  Future<void> reload() async {
    try {
      final me = Map<String, dynamic>.from(await _api.get('/partners/me') as Map);
      Prefs.cache('me', me);
      state = SessionState(_stageOf(me), me: me);
    } on ApiError catch (e) {
      if (e.status == 401 || e.status == 403) {
        await signOut(message: e.message);
        return;
      }
      if (state.me.isNotEmpty) {
        state = SessionState(state.stage, me: state.me, offline: true);
      } else {
        rethrow;
      }
    }
  }

  Future<void> signedIn(Map<String, dynamic> tokens) async {
    await _api.setTokens(tokens);
    await reload();
    Push.instance.register(ref);
  }

  Future<void> signOut({String? message}) async {
    try {
      await _api.post('/partners/auth/logout', {'token': await Push.instance.token()});
    } catch (_) {}
    await _api.clear();
    await Prefs.clearCache();
    state = SessionState(Stage.signedOut, message: message);
  }
}

final sessionProvider = StateNotifierProvider<Session, SessionState>((ref) => Session(ref));
