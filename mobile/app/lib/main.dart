import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

import 'core.dart';
import 'glass.dart';
import 'home.dart';
import 'search.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  Core.instance.start(); // warm the engine while the first frame draws
  runApp(const AniApp());
}

class AniApp extends StatelessWidget {
  const AniApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'aniclitr',
      debugShowCheckedModeBanner: false,
      theme: appTheme(),
      home: const Shell(),
    );
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      extendBody: true,
      body: Stack(children: [
        IndexedStack(index: _tab, children: const [HomePage(), SearchPage()]),
        Positioned(
          left: 0,
          right: 0,
          bottom: bottom + 14,
          child: Center(child: _TabBar(index: _tab, onTap: (i) => setState(() => _tab = i))),
        ),
      ]),
    );
  }
}

class _TabBar extends StatelessWidget {
  const _TabBar({required this.index, required this.onTap});
  final int index;
  final ValueChanged<int> onTap;

  static const _items = [
    (Icons.auto_awesome_rounded, 'Keşfet'),
    (Icons.search_rounded, 'Ara'),
  ];

  @override
  Widget build(BuildContext context) {
    return Glass(
      radius: 100,
      tint: 0.10,
      padding: const EdgeInsets.all(6),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < _items.length; i++)
          Pressable(
            onTap: () => onTap(i),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 320),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(100),
                color: i == index ? Colors.white.withValues(alpha: 0.16) : Colors.transparent,
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(_items[i].$1, size: 20, color: i == index ? Tokens.ink : Tokens.faint),
                AnimatedSize(
                  duration: const Duration(milliseconds: 320),
                  curve: Curves.easeOutCubic,
                  child: i == index
                      ? Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: Text(_items[i].$2,
                              style: const TextStyle(fontWeight: FontWeight.w600, color: Tokens.ink)),
                        )
                      : const SizedBox.shrink(),
                ),
              ]),
            ),
          ),
      ]),
    );
  }
}
