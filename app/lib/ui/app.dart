import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_info.dart';
import '../core/session.dart';
import '../core/settings.dart';
import 'screens/login.dart';
import 'shell.dart';
import 'theme.dart';

// The look lives in theme.dart and the widgets, never in the state or
// playback code. Themes are built once, on first use.
final _themes = <ThemeName, ThemeData>{};
ThemeData _theme(ThemeName name) => _themes.putIfAbsent(name, () => ttyTheme(Tty.named(name)));

/// Text scale of the computer apps. Sizes are the mockups' logical pixels
/// on every platform, but a point of a Mac screen is about a third bigger
/// than a dp of a phone: at 1 the text looks far bigger on the computer.
const desktopTextScale = 0.85;
final _desktop = Platform.isMacOS || Platform.isWindows || Platform.isLinux;

class TtyFmApp extends ConsumerWidget {
  const TtyFmApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (follow, dark, light, fixed) = ref.watch(
      settingsProvider.select((s) => (s.followSystem, s.darkTheme, s.lightTheme, s.fixedTheme)),
    );
    final session = ref.watch(sessionProvider);
    final configured = ref.watch(settingsProvider.select((s) => s.configured));
    return MaterialApp(
      title: appDisplayName,
      debugShowCheckedModeBanner: false,
      theme: _theme(follow ? light : fixed),
      darkTheme: _theme(dark),
      themeMode: follow ? ThemeMode.system : ThemeMode.light,
      // Above the navigator: pages, dialogs and menus all get it.
      builder: _desktop
          ? (context, child) {
              final scaler = MediaQuery.textScalerOf(context);
              return MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scaler.scale(desktopTextScale * 100) / 100)),
                child: child!,
              );
            }
          : null,
      home: session.when(
        loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
        error: (_, _) => const LoginScreen(),
        data: (token) => token != null && configured ? const AppShell() : const LoginScreen(),
      ),
    );
  }
}
