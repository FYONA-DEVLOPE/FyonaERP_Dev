import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'core/l10n.dart';
import 'core/prefs.dart';
import 'core/push.dart';
import 'core/session.dart';
import 'core/theme.dart';
import 'core/settings_state.dart';
import 'screens/auth.dart';
import 'screens/intro.dart';
import 'screens/shell.dart';
import 'screens/status.dart';
import 'screens/update.dart';
import 'widgets/switchers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Prefs.init();
  await initializeDateFormatting('ar');
  await initializeDateFormatting('en');
  Push.instance.init(); // not awaited: the intro starts at once
  runApp(const ProviderScope(child: PartnersApp()));
}

class PartnersApp extends ConsumerWidget {
  const PartnersApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(localeProvider);
    final dark = ref.watch(darkProvider);
    SystemChrome.setSystemUIOverlayStyle(dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark);
    return MaterialApp(
      title: 'FYONA Partners',
      debugShowCheckedModeBanner: false,
      theme: fyTheme(false),
      darkTheme: fyTheme(true),
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      themeAnimationDuration: const Duration(milliseconds: 380),
      locale: Locale(lang),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => SwitchFxHost(child: child ?? const SizedBox()),
      home: const _Root(),
    );
  }
}

class _Root extends ConsumerStatefulWidget {
  const _Root();
  @override
  ConsumerState<_Root> createState() => _RootState();
}

class _RootState extends ConsumerState<_Root> {
  bool _introDone = false;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final upd = ref.watch(appUpdateProvider);
    final Widget page;
    if (upd != null && _introDone) {
      // A required update from the administration comes before everything.
      page = UpdateScreen(key: const ValueKey('update'), update: upd);
    } else if (!_introDone || s.stage == Stage.loading) {
      page = IntroScreen(key: const ValueKey('intro'), onDone: () => setState(() => _introDone = true));
    } else {
      page = switch (s.stage) {
        Stage.signedOut => const AuthScreen(key: ValueKey('auth')),
        Stage.approved => const Shell(key: ValueKey('shell')),
        _ => const StatusScreen(key: ValueKey('status')),
      };
    }
    return UpdateWatch(child: AnimatedSwitcher(
      duration: const Duration(milliseconds: 650),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, a) => FadeTransition(
        opacity: a,
        child: ScaleTransition(scale: Tween(begin: .98, end: 1.0).animate(a), child: child),
      ),
      child: page,
    ));
  }
}
