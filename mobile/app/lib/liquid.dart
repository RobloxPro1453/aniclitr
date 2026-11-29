// The floating tab bar. At rest the selected tab sits in a glowing glass orb;
// touch the bar and the orb swells into a clear liquid-glass lens bigger
// than the bar itself (it spills over the edges), magnifying what is under
// it, and follows the finger. Let go and it springs back into an orb.
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import 'glass.dart';

class LiquidTab {
  const LiquidTab(this.icon, this.label, {this.badge = 0});
  final IconData icon;
  final String label;
  final int badge;
}

class LiquidTabBar extends StatefulWidget {
  const LiquidTabBar({super.key, required this.tabs, required this.index, required this.onChanged});
  final List<LiquidTab> tabs;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  State<LiquidTabBar> createState() => _LiquidTabBarState();
}

class _LiquidTabBarState extends State<LiquidTabBar> with TickerProviderStateMixin {
  static const _move = SpringDescription(mass: 1, stiffness: 360, damping: 22);
  static const _h = 66.0;
  static const _inset = 8.0;

  late final AnimationController _x = AnimationController.unbounded(vsync: this, value: widget.index.toDouble());
  // 0 = resting orb, 1 = pressed lens (springy both ways)
  late final AnimationController _press = AnimationController.unbounded(vsync: this, value: 0);
  double _itemW = 1;
  bool _down = false;
  bool _dragged = false;

  @override
  void didUpdateWidget(LiquidTabBar old) {
    super.didUpdateWidget(old);
    if (!_down && (_x.value - widget.index).abs() > 0.001 && !_x.isAnimating) _moveTo(widget.index, 0);
  }

  @override
  void dispose() {
    _x.dispose();
    _press.dispose();
    super.dispose();
  }

  void _moveTo(int i, double v) => _x.animateWith(SpringSimulation(_move, _x.value, i.toDouble(), v));

  void _pressTo(double target) =>
      _press.animateWith(SpringSimulation(const SpringDescription(mass: 1, stiffness: 520, damping: 26), _press.value, target, 0));

  double _pos(double dx) => (dx / _itemW - 0.5).clamp(-0.25, widget.tabs.length - 0.75).toDouble();

  void _down_(Offset p) {
    _down = true;
    _dragged = false;
    _pressTo(1);
    HapticFeedback.lightImpact();
  }

  void _release(double velocity, {int? tapped}) {
    if (!_down) return;
    _down = false;
    _pressTo(0);
    final n = widget.tabs.length;
    final target = tapped ?? (_x.value + velocity * 0.08).round().clamp(0, n - 1).toInt();
    HapticFeedback.selectionClick();
    _moveTo(target, velocity);
    if (target != widget.index) widget.onChanged(target);
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.tabs.length;
    final width = (MediaQuery.sizeOf(context).width - 40).clamp(260.0, 400.0).toDouble();
    _itemW = (width - _inset * 2) / n;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (d) => _down_(d.localPosition),
      onTapUp: (d) => _release(0, tapped: _pos(d.localPosition.dx - _inset).round().clamp(0, n - 1).toInt()),
      onTapCancel: () {
        if (!_dragged) _release(0, tapped: widget.index);
      },
      onHorizontalDragStart: (d) {
        if (!_down) _down_(d.localPosition);
        _dragged = true;
        _x.stop();
      },
      onHorizontalDragUpdate: (d) {
        final before = _x.value.round();
        _x.value = _pos(d.localPosition.dx - _inset);
        if (_x.value.round() != before) HapticFeedback.selectionClick();
      },
      onHorizontalDragEnd: (d) => _release(d.velocity.pixelsPerSecond.dx / _itemW),
      onHorizontalDragCancel: () => _release(0),
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: Listenable.merge([_x, _press]),
          builder: (context, _) {
            final x = _x.value;
            final p = _press.value.clamp(-0.2, 1.3).toDouble(); // overshoots a little: jelly
            final speed = (_x.velocity.abs() / 9).clamp(0.0, 0.4).toDouble();
            // orb (54×54) → lens: a wide capsule, two items across, spilling over the bar
            final w = lerpDouble(54, _itemW * 2.05, p)! * (1 + speed);
            final h = lerpDouble(54, _h + 30, p)! * (1 - speed * 0.25);
            final cx = _inset + (x + 0.5) * _itemW;
            final left = cx - w / 2;
            final top = (_h - h) / 2;
            Widget icons(bool lens) => Row(children: [
                  const SizedBox(width: _inset),
                  for (var i = 0; i < n; i++)
                    SizedBox(
                      width: _itemW,
                      height: _h,
                      child: _Icon(tab: widget.tabs[i], near: (1 - (x - i).abs()).clamp(0.0, 1.0).toDouble(), lens: lens),
                    ),
                ]);
            return SizedBox(
              width: width,
              height: _h,
              child: Stack(clipBehavior: Clip.none, children: [
                // the bar: frosted, lit on top, a shadow under it
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(100),
                      boxShadow: const [BoxShadow(color: Color(0x70000000), blurRadius: 28, offset: Offset(0, 12))],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(100),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
                        child: CustomPaint(
                          painter: _BarPainter(),
                          child: const SizedBox.expand(),
                        ),
                      ),
                    ),
                  ),
                ),
                // the resting orb's glow, under the icons
                Positioned(
                  left: left,
                  top: top,
                  width: w,
                  height: h,
                  child: IgnorePointer(child: Opacity(opacity: (1 - p).clamp(0.0, 1.0).toDouble(), child: const _Orb())),
                ),
                icons(false),
                // the lens over everything: clear glass that magnifies
                if (p > 0.02)
                  Positioned(
                    left: left,
                    top: top,
                    width: w,
                    height: h,
                    child: IgnorePointer(
                      child: Opacity(
                        opacity: p.clamp(0.0, 1.0).toDouble(),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(h / 2),
                          child: Stack(children: [
                            Positioned.fill(
                              child: BackdropFilter(
                                filter: ImageFilter.blur(sigmaX: 1.2, sigmaY: 1.2),
                                child: const ColoredBox(color: Color(0x0FFFFFFF)),
                              ),
                            ),
                            Positioned(
                              left: -left,
                              top: -top,
                              width: width,
                              height: _h,
                              child: Transform(
                                transform: Matrix4.identity()
                                  ..translateByDouble(cx, _h / 2, 0, 1)
                                  ..scaleByDouble(1.38, 1.38, 1, 1)
                                  ..translateByDouble(-cx, -_h / 2, 0, 1),
                                child: icons(true),
                              ),
                            ),
                            Positioned.fill(child: CustomPaint(painter: _LensPainter())),
                          ]),
                        ),
                      ),
                    ),
                  ),
              ]),
            );
          },
        ),
      ),
    );
  }
}

class _BarPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final r = RRect.fromRectAndRadius(rect, Radius.circular(size.height / 2));
    canvas.drawRRect(r, Paint()..color = const Color(0x8C0B0C16));
    canvas.drawRRect(
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x33FFFFFF), Color(0x14FFFFFF), Color(0x1AFFFFFF)],
          stops: [0, 0.6, 1],
        ).createShader(rect),
    );
    canvas.drawRRect(
      r.deflate(0.6),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xA6FFFFFF), Color(0x14FFFFFF), Color(0x0DFFFFFF), Color(0x40FFFFFF)],
          stops: [0, 0.35, 0.7, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_BarPainter old) => false;
}

/// The resting selection: a round glass bead lit violet from inside.
class _Orb extends StatelessWidget {
  const _Orb();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          center: const Alignment(0, -0.2),
          colors: [Tokens.accent2.withValues(alpha: 0.75), Tokens.accent2.withValues(alpha: 0.28), Tokens.accent2.withValues(alpha: 0.05)],
          stops: const [0, 0.65, 1],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.35), width: 1),
        boxShadow: [BoxShadow(color: Tokens.accent2.withValues(alpha: 0.55), blurRadius: 22, spreadRadius: 1)],
      ),
    );
  }
}

/// The pressed lens edge: thick bright rim, a specular streak, faint colour
/// fringes like real refraction.
class _LensPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rad = Radius.circular(size.height / 2);
    final r = RRect.fromRectAndRadius(rect, rad);
    // colour fringes
    canvas.drawRRect(
      r.deflate(2.2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5)
        ..shader = const LinearGradient(
          colors: [Color(0x5566CCFF), Color(0x00FFFFFF), Color(0x55FF88DD)],
        ).createShader(rect),
    );
    // the rim
    canvas.drawRRect(
      r.deflate(0.8),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xEEFFFFFF), Color(0x33FFFFFF), Color(0x22FFFFFF), Color(0xAAFFFFFF)],
          stops: [0, 0.35, 0.65, 1],
        ).createShader(rect),
    );
    // inner shade at the bottom edge: the glass has volume
    canvas.drawRRect(
      r.deflate(3),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3)
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00000000), Color(0x30000000)],
        ).createShader(rect),
    );
    final streak = Rect.fromLTWH(size.width * 0.18, size.height * 0.1, size.width * 0.36, size.height * 0.13);
    canvas.drawRRect(
      RRect.fromRectAndRadius(streak, Radius.circular(streak.height)),
      Paint()..shader = const LinearGradient(colors: [Color(0xA0FFFFFF), Color(0x00FFFFFF)]).createShader(streak),
    );
  }

  @override
  bool shouldRepaint(_LensPainter old) => false;
}

class _Icon extends StatelessWidget {
  const _Icon({required this.tab, required this.near, required this.lens});
  final LiquidTab tab;
  final double near;
  final bool lens;

  @override
  Widget build(BuildContext context) {
    final color = lens ? Tokens.ink : Color.lerp(Tokens.sub, Tokens.ink, near)!;
    return Center(
      child: Stack(clipBehavior: Clip.none, children: [
        Icon(tab.icon, size: 25, color: color),
        if (tab.badge > 0)
          Positioned(
            right: -8,
            top: -4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(color: Tokens.accent, borderRadius: BorderRadius.circular(10)),
              child: Text('${tab.badge}', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Tokens.bg)),
            ),
          ),
      ]),
    );
  }
}
