// The look: deep night background with soft colour glows, frosted "liquid
// glass" surfaces, iOS-like springy presses. One place for every token.
import 'dart:ui';

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class Tokens {
  static const bg = Color(0xFF07080D);
  static const ink = Color(0xFFF4F5FA);
  static const sub = Color(0xB3E6E8F2); // 70%
  static const faint = Color(0x73E6E8F2); // 45%
  static const accent = Color(0xFF7CA7FF);
  static const accent2 = Color(0xFFB892FF);
  static const radius = 22.0;
  static const radiusSm = 14.0;
  static const pad = 20.0;
}

Color parseHex(String hex, [Color fallback = Tokens.accent]) {
  final h = hex.replaceFirst('#', '');
  if (h.length != 6) return fallback;
  final v = int.tryParse(h, radix: 16);
  return v == null ? fallback : Color(0xFF000000 | v);
}

ThemeData appTheme() {
  final base = ThemeData(brightness: Brightness.dark, useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: Tokens.bg,
    colorScheme: base.colorScheme.copyWith(primary: Tokens.accent, secondary: Tokens.accent2, surface: Tokens.bg),
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: CupertinoPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
    }),
    textTheme: base.textTheme.apply(bodyColor: Tokens.ink, displayColor: Tokens.ink).copyWith(
          displaySmall: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: -0.8, color: Tokens.ink),
          titleLarge: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.4, color: Tokens.ink),
          titleMedium: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, letterSpacing: -0.2, color: Tokens.ink),
          bodyMedium: const TextStyle(fontSize: 15, height: 1.4, color: Tokens.sub),
          bodySmall: const TextStyle(fontSize: 13, color: Tokens.faint),
        ),
  );
}

/// A frosted pane: blurs what is behind it, with a thin light rim on top.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.radius = Tokens.radius,
    this.padding = EdgeInsets.zero,
    this.blur = 24,
    this.tint = 0.08,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final double blur;
  final double tint;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    return ClipRRect(
      borderRadius: r,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: r,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withValues(alpha: tint + 0.06),
                Colors.white.withValues(alpha: tint * 0.5),
              ],
            ),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14), width: 0.8),
          ),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Soft colour glows behind everything; [color] follows the title on screen.
class Ambient extends StatelessWidget {
  const Ambient({super.key, this.color = Tokens.accent, this.child});
  final Color color;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      const Positioned.fill(child: ColoredBox(color: Tokens.bg)),
      _glow(const Alignment(-1.1, -0.9), color.withValues(alpha: 0.55), 420),
      _glow(const Alignment(1.2, -0.2), Tokens.accent2.withValues(alpha: 0.30), 360),
      _glow(const Alignment(-0.6, 1.1), Tokens.accent.withValues(alpha: 0.22), 380),
      if (child != null) Positioned.fill(child: child!),
    ]);
  }

  Widget _glow(Alignment a, Color c, double size) => Positioned.fill(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeOutCubic,
          alignment: a,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(colors: [c, c.withValues(alpha: 0)]),
            ),
          ),
        ),
      );
}

/// iOS-style press: shrinks a little with a spring and ticks the haptics.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, this.onTap, this.scale = 0.96});
  final Widget child;
  final VoidCallback? onTap;
  final double scale;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _set(true),
      onTapCancel: () => _set(false),
      onTapUp: (_) => _set(false),
      onTap: widget.onTap == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              widget.onTap!();
            },
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: Duration(milliseconds: _down ? 90 : 320),
        curve: _down ? Curves.easeOut : Curves.elasticOut,
        child: widget.child,
      ),
    );
  }
}

/// A poster image with a quiet placeholder and fade-in.
class Poster extends StatelessWidget {
  const Poster(this.url, {super.key, this.radius = Tokens.radiusSm, this.fit = BoxFit.cover});
  final String url;
  final double radius;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: url.isEmpty
          ? const ColoredBox(color: Color(0x14FFFFFF))
          : Image.network(
              url,
              fit: fit,
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0x14FFFFFF)),
              frameBuilder: (_, child, frame, sync) => sync
                  ? child
                  : AnimatedOpacity(
                      opacity: frame == null ? 0 : 1,
                      duration: const Duration(milliseconds: 380),
                      curve: Curves.easeOut,
                      child: frame == null ? const ColoredBox(color: Color(0x14FFFFFF)) : child,
                    ),
            ),
    );
  }
}

/// A small glass pill for meta data and choices.
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.selected = false, this.onTap, this.icon});
  final String text;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final child = AnimatedContainer(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(100),
        color: selected ? Tokens.ink : Colors.white.withValues(alpha: 0.10),
        border: Border.all(color: Colors.white.withValues(alpha: selected ? 0 : 0.14), width: 0.8),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[
          Icon(icon, size: 14, color: selected ? Tokens.bg : Tokens.sub),
          const SizedBox(width: 6),
        ],
        Text(text,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: selected ? Tokens.bg : Tokens.ink,
            )),
      ]),
    );
    return onTap == null ? child : Pressable(onTap: onTap, child: child);
  }
}

/// Shimmering placeholder while content loads.
class Shimmer extends StatefulWidget {
  const Shimmer({super.key, this.width, this.height, this.radius = Tokens.radiusSm});
  final double? width;
  final double? height;
  final double radius;

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))
    ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) => Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.radius),
          gradient: LinearGradient(
            begin: Alignment(-1 + 2 * _c.value - 0.6, 0),
            end: Alignment(-1 + 2 * _c.value + 0.6, 0),
            colors: const [Color(0x0FFFFFFF), Color(0x24FFFFFF), Color(0x0FFFFFFF)],
          ),
        ),
      ),
    );
  }
}

/// A calm message with an optional retry.
class Notice extends StatelessWidget {
  const Notice(this.text, {super.key, this.onRetry, this.icon = Icons.wifi_off_rounded});
  final String text;
  final VoidCallback? onRetry;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 34, color: Tokens.faint),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium),
          if (onRetry != null) ...[
            const SizedBox(height: 16),
            Pill('Tekrar dene', icon: Icons.refresh_rounded, onTap: onRetry),
          ],
        ]),
      ),
    );
  }
}
