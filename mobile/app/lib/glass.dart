// The look: deep night background with soft colour glows, "liquid glass"
// surfaces (blur + saturation, a specular rim), springy iOS motion. Every
// token and shared widget lives here.
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder, CupertinoActivityIndicator;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class Tokens {
  static const bg = Color(0xFF06070C);
  static const ink = Color(0xFFF5F6FB);
  static const sub = Color(0xB8E6E8F2); // 72%
  static const faint = Color(0x73E6E8F2); // 45%
  static const accent = Color(0xFF7FA8FF);
  static const accent2 = Color(0xFFB792FF);
  static const good = Color(0xFF5BE3A1);
  static const warn = Color(0xFFFFB35C);
  static const bad = Color(0xFFFF6B7A);
  static const radius = 24.0;
  static const radiusSm = 14.0;
  static const pad = 20.0;
  static const spring = Curves.easeOutBack;
  static const ease = Curves.easeOutCubic;
}

/// Upper case by Turkish rules: i → İ, ı → I ("İyi geceler" → "İYİ GECELER").
String upperTr(String s) => s.replaceAll('i', 'İ').replaceAll('ı', 'I').toUpperCase();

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
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Color(0xF0202232),
      contentTextStyle: TextStyle(color: Tokens.ink, fontSize: 14),
    ),
    textTheme: base.textTheme.apply(bodyColor: Tokens.ink, displayColor: Tokens.ink).copyWith(
          displaySmall: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: -0.9, color: Tokens.ink),
          titleLarge: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.45, color: Tokens.ink),
          titleMedium: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, letterSpacing: -0.2, color: Tokens.ink),
          bodyMedium: const TextStyle(fontSize: 15, height: 1.4, color: Tokens.sub),
          bodySmall: const TextStyle(fontSize: 13, color: Tokens.faint),
        ),
  );
}

void toast(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(text),
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 104),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ));
}

/// Liquid glass: a faint inner sheen and a rim lit from the top-left like a
/// curved glass edge. [frost] also blurs and saturates what is behind it;
/// that is costly, so only floating chrome (bars, sheets, the player) asks
/// for it — rows in scrolling lists get the same look without the blur.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.radius = Tokens.radius,
    this.padding = EdgeInsets.zero,
    this.blur = 26,
    this.tint = 0.08,
    this.color,
    this.frost = false,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final double blur;
  final double tint;
  final Color? color;
  final bool frost;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    if (!frost) {
      return CustomPaint(
        foregroundPainter: _RimPainter(radius),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: r,
            color: color,
            gradient: color != null
                ? null
                : LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Colors.white.withValues(alpha: tint + 0.09),
                      Colors.white.withValues(alpha: tint * 0.55),
                      Colors.white.withValues(alpha: tint * 0.85),
                    ],
                    stops: const [0, 0.55, 1],
                  ),
          ),
          child: Padding(padding: padding, child: child),
        ),
      );
    }
    return ClipRRect(
      borderRadius: r,
      child: BackdropFilter(
        filter: ImageFilter.compose(
          outer: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          inner: const ColorFilter.matrix(_saturate),
        ),
        child: CustomPaint(
          foregroundPainter: _RimPainter(radius),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: r,
              color: color,
              gradient: color != null
                  ? null
                  : LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Colors.white.withValues(alpha: tint + 0.07),
                        Colors.white.withValues(alpha: tint * 0.35),
                        Colors.white.withValues(alpha: tint * 0.7),
                      ],
                      stops: const [0, 0.55, 1],
                    ),
            ),
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}

// 1.5× saturation: glass that makes colours behind it glow.
const _saturate = <double>[
  1.394, -0.358, -0.036, 0, 0, //
  -0.107, 1.143, -0.036, 0, 0, //
  -0.107, -0.358, 1.465, 0, 0, //
  0, 0, 0, 1, 0,
];

class _RimPainter extends CustomPainter {
  _RimPainter(this.radius);
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rr = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)).deflate(0.5);
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0x80FFFFFF), Color(0x14FFFFFF), Color(0x0AFFFFFF), Color(0x40FFFFFF)],
        stops: [0, 0.4, 0.7, 1],
      ).createShader(Offset.zero & size);
    canvas.drawRRect(rr, rim);
  }

  @override
  bool shouldRepaint(_RimPainter old) => old.radius != radius;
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
      _glow(const Alignment(-1.1, -0.95), color.withValues(alpha: 0.50), 460),
      _glow(const Alignment(1.25, -0.25), Tokens.accent2.withValues(alpha: 0.26), 380),
      _glow(const Alignment(-0.7, 1.15), Tokens.accent.withValues(alpha: 0.18), 400),
      if (child != null) Positioned.fill(child: child!),
    ]);
  }

  Widget _glow(Alignment a, Color c, double size) => Positioned.fill(
        child: IgnorePointer(
          child: TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: c),
            duration: const Duration(milliseconds: 900),
            curve: Tokens.ease,
            builder: (_, col, __) => Align(
              alignment: a,
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(colors: [col ?? c, (col ?? c).withValues(alpha: 0)]),
                ),
              ),
            ),
          ),
        ),
      );
}

/// iOS-style press: shrinks with a spring and ticks the haptics.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, this.onTap, this.onLongPress, this.scale = 0.95});
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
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
    final enabled = widget.onTap != null || widget.onLongPress != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => _set(true) : null,
      onTapCancel: () => _set(false),
      onTapUp: (_) => _set(false),
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              _set(false);
              HapticFeedback.mediumImpact();
              widget.onLongPress!();
            },
      onTap: widget.onTap == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              widget.onTap!();
            },
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: Duration(milliseconds: _down ? 110 : 420),
        curve: _down ? Curves.easeOut : Curves.elasticOut,
        child: widget.child,
      ),
    );
  }
}

/// Slides up and fades in once, [index] staggering a list.
class Appear extends StatelessWidget {
  const Appear({super.key, required this.child, this.index = 0, this.dy = 22});
  final Widget child;
  final int index;
  final double dy;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 420 + index.clamp(0, 10) * 55),
      curve: Tokens.ease,
      builder: (_, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, dy * (1 - t)), child: Transform.scale(scale: 0.97 + 0.03 * t, child: child)),
      ),
      child: child,
    );
  }
}

int _bucket(double px) => px <= 360 ? 360 : (px <= 720 ? 720 : 1280);

/// Hero flights carry the picture already on screen (no blank frame while
/// the destination decodes its own copy).
Widget posterShuttle(BuildContext flight, Animation<double> a, HeroFlightDirection dir, BuildContext from, BuildContext to) {
  final hero = (dir == HeroFlightDirection.push ? from.widget : to.widget) as Hero;
  return hero.child;
}

/// A poster image with a quiet placeholder and fade-in; local files too.
class Poster extends StatelessWidget {
  const Poster(this.url, {super.key, this.radius = Tokens.radiusSm, this.fit = BoxFit.cover});
  final String url;
  final double radius;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    const empty = ColoredBox(color: Color(0x14FFFFFF), child: Center(child: Icon(Icons.movie_outlined, color: Tokens.faint)));
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: url.isEmpty
          ? empty
          : LayoutBuilder(builder: (context, c) {
              final w = c.maxWidth.isFinite ? _bucket(c.maxWidth * dpr) : null;
              return Image.network(
                url,
                fit: fit,
                cacheWidth: w,
                gaplessPlayback: true,
                errorBuilder: (_, __, ___) => empty,
                frameBuilder: (_, child, frame, sync) => sync
                    ? child
                    : AnimatedOpacity(
                        opacity: frame == null ? 0 : 1,
                        duration: const Duration(milliseconds: 420),
                        curve: Curves.easeOut,
                        child: frame == null ? const ColoredBox(color: Color(0x14FFFFFF)) : child,
                      ),
              );
            }),
    );
  }
}

/// A small glass pill for meta data and choices.
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.selected = false, this.onTap, this.icon, this.color});
  final String text;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? Tokens.bg : (color ?? Tokens.ink);
    final child = AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      curve: Tokens.ease,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(100),
        color: selected ? Tokens.ink : (color ?? Colors.white).withValues(alpha: color != null ? 0.16 : 0.10),
        border: Border.all(color: Colors.white.withValues(alpha: selected ? 0 : 0.14), width: 0.8),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[
          Icon(icon, size: 15, color: fg),
          const SizedBox(width: 6),
        ],
        Text(text, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: fg)),
      ]),
    );
    return onTap == null ? child : Pressable(onTap: onTap, child: child);
  }
}

/// A round glass icon button.
class GlassIcon extends StatelessWidget {
  const GlassIcon(this.icon, {super.key, this.onTap, this.size = 20, this.pad = 10, this.color = Tokens.ink});
  final IconData icon;
  final VoidCallback? onTap;
  final double size;
  final double pad;
  final Color color;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        scale: 0.88,
        child: Glass(radius: 100, frost: true, padding: EdgeInsets.all(pad), child: Icon(icon, size: size, color: color)),
      );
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
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))..repeat();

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
            colors: const [Color(0x0FFFFFFF), Color(0x26FFFFFF), Color(0x0FFFFFFF)],
          ),
        ),
      ),
    );
  }
}

/// A calm message with an optional action.
class Notice extends StatelessWidget {
  const Notice(this.text, {super.key, this.onRetry, this.icon = Icons.wifi_off_rounded, this.action = 'Tekrar dene'});
  final String text;
  final VoidCallback? onRetry;
  final IconData icon;
  final String action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Appear(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 38, color: Tokens.faint),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium),
            if (onRetry != null) ...[
              const SizedBox(height: 16),
              Pill(action, icon: Icons.refresh_rounded, onTap: onRetry),
            ],
          ]),
        ),
      ),
    );
  }
}

class Spinner extends StatelessWidget {
  const Spinner({super.key, this.size = 14});
  final double size;
  @override
  Widget build(BuildContext context) => CupertinoActivityIndicator(radius: size / 1.4, color: Tokens.ink);
}

/// A circular progress ring (downloads).
class Ring extends StatelessWidget {
  const Ring({super.key, required this.value, this.size = 30, this.stroke = 3, this.color = Tokens.accent, this.child});
  final double value;
  final double size;
  final double stroke;
  final Color color;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(end: value.clamp(0, 1)),
      duration: const Duration(milliseconds: 600),
      curve: Tokens.ease,
      builder: (_, v, __) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _RingPainter(v, stroke, color),
          child: Center(child: child),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.v, this.stroke, this.color);
  final double v;
  final double stroke;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = (math.min(size.width, size.height) - stroke) / 2;
    final c = size.center(Offset.zero);
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..color = Colors.white.withValues(alpha: 0.14));
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r),
      -math.pi / 2,
      2 * math.pi * v,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_RingPainter o) => o.v != v || o.color != color;
}

/// A thin animated progress bar.
class Bar extends StatelessWidget {
  const Bar({super.key, required this.value, this.height = 4, this.color = Tokens.accent});
  final double value;
  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child: Stack(children: [
          const Positioned.fill(child: ColoredBox(color: Color(0x24FFFFFF))),
          TweenAnimationBuilder<double>(
            tween: Tween(end: value.clamp(0, 1)),
            duration: const Duration(milliseconds: 600),
            curve: Tokens.ease,
            builder: (_, v, __) => FractionallySizedBox(
              widthFactor: v,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [color, Color.lerp(color, Tokens.accent2, 0.6)!]),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// An iOS large-title page: the big title scrolls away and a slim frosted
/// bar with the small title fades in at the top.
class LargeTitlePage extends StatefulWidget {
  const LargeTitlePage({
    super.key,
    required this.title,
    required this.slivers,
    this.kicker,
    this.trailing,
    this.onRefresh,
    this.glow = Tokens.accent,
    this.below,
  });

  final String title;
  final String? kicker;
  final Widget? trailing;
  final Widget? below; // under the large title (search field…)
  final List<Widget> slivers;
  final Future<void> Function()? onRefresh;
  final Color glow;

  @override
  State<LargeTitlePage> createState() => _LargeTitlePageState();
}

class _LargeTitlePageState extends State<LargeTitlePage> {
  final _scroll = ScrollController();
  // 0: large title visible … 1: collapsed; only the title layers listen
  final _t = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final t = (_scroll.offset / 56).clamp(0.0, 1.0).toDouble();
      if ((t - _t.value).abs() > 0.01 || (t == 0) != (_t.value == 0) || (t == 1) != (_t.value == 1)) _t.value = t;
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final tt = Theme.of(context).textTheme;
    Widget view = CustomScrollView(
      controller: _scroll,
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(Tokens.pad, top + 14, Tokens.pad, 10),
            child: ValueListenableBuilder<double>(
              valueListenable: _t,
              builder: (_, t, child) => Opacity(opacity: 1 - t * 0.9, child: child),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (widget.kicker != null)
                  Text(upperTr(widget.kicker!), style: tt.bodySmall?.copyWith(letterSpacing: 1.4, fontWeight: FontWeight.w600)),
                Row(children: [
                  Expanded(child: Text(widget.title, style: tt.displaySmall)),
                  if (widget.trailing != null) widget.trailing!,
                ]),
                if (widget.below != null) ...[const SizedBox(height: 14), widget.below!],
              ]),
            ),
          ),
        ),
        ...widget.slivers,
        const SliverToBoxAdapter(child: SizedBox(height: 130)),
      ],
    );
    if (widget.onRefresh != null) {
      view = RefreshIndicator.adaptive(onRefresh: widget.onRefresh!, edgeOffset: top, child: view);
    }
    return Ambient(
      color: widget.glow,
      child: Stack(children: [
        Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 860), child: view)),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: ValueListenableBuilder<double>(
            valueListenable: _t,
            builder: (_, t, child) =>
                t == 0 ? const SizedBox.shrink() : IgnorePointer(ignoring: t < 0.9, child: Opacity(opacity: t, child: child)),
            child: RepaintBoundary(
              child: ClipRect(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                  child: Container(
                    padding: EdgeInsets.only(top: top, bottom: 10),
                    decoration: BoxDecoration(
                      color: Tokens.bg.withValues(alpha: 0.55),
                      border: const Border(bottom: BorderSide(color: Color(0x1FFFFFFF), width: 0.5)),
                    ),
                    alignment: Alignment.center,
                    child: Text(widget.title, style: tt.titleMedium),
                  ),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

Widget sectionTitle(BuildContext context, String text, {Widget? trailing}) => SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Tokens.pad, 26, Tokens.pad, 12),
        child: Row(children: [
          Expanded(child: Text(text, style: Theme.of(context).textTheme.titleLarge)),
          if (trailing != null) trailing,
        ]),
      ),
    );

/// A frosted bottom sheet with a grabber.
Future<T?> showGlassSheet<T>(BuildContext context, Widget Function(BuildContext) builder) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x66000000),
    builder: (ctx) => Padding(
      padding: EdgeInsets.fromLTRB(10, 0, 10, MediaQuery.paddingOf(ctx).bottom + 10),
      child: Glass(
        radius: 30,
        tint: 0.10,
        blur: 34,
        frost: true,
        color: const Color(0xCC14151F),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 8),
          Container(width: 38, height: 5, decoration: BoxDecoration(color: Tokens.faint, borderRadius: BorderRadius.circular(5))),
          Flexible(child: builder(ctx)),
        ]),
      ),
    ),
  );
}

/// One row inside a sheet: icon, label, optional check.
class SheetRow extends StatelessWidget {
  const SheetRow({super.key, required this.label, this.icon, this.selected = false, this.onTap, this.detail, this.color});
  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback? onTap;
  final String? detail;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      scale: 0.98,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        child: Row(children: [
          if (icon != null) ...[Icon(icon, size: 21, color: color ?? Tokens.sub), const SizedBox(width: 14)],
          Expanded(child: Text(label, style: TextStyle(fontSize: 16, color: color ?? Tokens.ink, fontWeight: FontWeight.w500))),
          if (detail != null) Text(detail!, style: const TextStyle(color: Tokens.faint, fontSize: 14)),
          AnimatedOpacity(
            opacity: selected ? 1 : 0,
            duration: const Duration(milliseconds: 200),
            child: const Padding(padding: EdgeInsets.only(left: 8), child: Icon(Icons.check_rounded, color: Tokens.accent, size: 20)),
          ),
        ]),
      ),
    );
  }
}
