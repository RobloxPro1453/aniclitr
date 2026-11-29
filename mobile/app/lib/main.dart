import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

import 'core.dart';
import 'downloads.dart';
import 'errors.dart';
import 'glass.dart';
import 'home.dart';
import 'library.dart';
import 'liquid.dart';
import 'search.dart';
import 'settings.dart';
import 'updater.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // nothing fails silently: framework, async and engine errors are all shown
  FlutterError.onError = (d) {
    FlutterError.presentError(d);
    ErrorLog.instance.report(d.exception, stack: d.stack, where: 'Arayüz');
  };
  PlatformDispatcher.instance.onError = (e, st) {
    ErrorLog.instance.report(e, stack: st, where: 'Arka plan');
    return true;
  };
  MediaKit.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  // warm the engine while the first frame draws
  Core.instance.start().then((_) {
    Downloads.instance.start();
    Library.instance.refresh();
    Updater.instance.check();
  }).catchError((Object e, StackTrace st) {
    ErrorLog.instance.report(e, stack: st, where: 'Motor başlatılamadı');
  });
  runApp(const AniApp());
}

class AniApp extends StatelessWidget {
  const AniApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'aniclitr',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: messengerKey,
      theme: appTheme(),
      home: const Shell(),
    );
  }
}

/// Lets any screen switch tabs (e.g. "go to downloads").
class ShellScope extends InheritedWidget {
  const ShellScope({super.key, required this.go, required super.child});
  final ValueChanged<int> go;
  static ShellScope? of(BuildContext c) => c.dependOnInheritedWidgetOfExactType<ShellScope>();
  @override
  bool updateShouldNotify(ShellScope old) => false;
}

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;

  static const _pages = [HomePage(), SearchPage(), LibraryPage(), DownloadsPage(), SettingsPage()];

  void _go(int i) {
    if (i == _tab) return;
    setState(() => _tab = i);
    if (i == 0 || i == 2) Library.instance.refresh();
    if (i == 3) Downloads.instance.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return ShellScope(
      go: _go,
      child: Scaffold(
        extendBody: true,
        resizeToAvoidBottomInset: false,
        body: Stack(children: [
          for (var i = 0; i < _pages.length; i++)
            Positioned.fill(
              // the fade must keep ticking while a page leaves: only the
              // page's own content is paused, never the transition itself
              child: IgnorePointer(
                ignoring: i != _tab,
                child: AnimatedOpacity(
                  opacity: i == _tab ? 1 : 0,
                  duration: const Duration(milliseconds: 260),
                  curve: Tokens.ease,
                  child: AnimatedScale(
                    scale: i == _tab ? 1 : 0.97,
                    duration: const Duration(milliseconds: 360),
                    curve: Tokens.ease,
                    child: TickerMode(enabled: i == _tab, child: _pages[i]),
                  ),
                ),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: bottom + 12,
            child: Center(
              child: ListenableBuilder(
                listenable: Downloads.instance,
                builder: (_, __) {
                  final busy = Downloads.instance.info.jobs.where((j) => j.isActive || j.isQueued).length;
                  return LiquidTabBar(
                    index: _tab,
                    onChanged: _go,
                    tabs: [
                      const LiquidTab(Icons.home_rounded, 'Keşfet'),
                      const LiquidTab(Icons.search_rounded, 'Ara'),
                      const LiquidTab(Icons.menu_book_rounded, 'Kitaplık'),
                      LiquidTab(Icons.download_rounded, 'İndirilenler', badge: busy),
                      const LiquidTab(Icons.settings_rounded, 'Ayarlar'),
                    ],
                  );
                },
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
