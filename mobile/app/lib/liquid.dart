// The floating tab bar: a liquid-glass capsule whose selection is a drop of
// glass on a spring. It stretches with speed, squashes, overshoots and
// settles; you can drag it across the bar and the icons swell beneath it.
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
  static const _spring = SpringDescription(mass: 1, stiffness: 420, damping: 23);
  static const _h = 64.0;

  late final AnimationController _x = AnimationController.unbounded(vsync: this, value: widget.index.toDouble());
  late final AnimationController _lift = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));
  double _itemW = 1;
  bool _dragging = false;

  @override
  void didUpdateWidget(LiquidTabBar old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index && !_dragging) _springTo(widget.index, 0);
  }

  @override
  void dispose() {
    _x.dispose();
    _lift.dispose();
    super.dispose();
  }

  void _springTo(int i, double velocity) {
    _x.animateWith(SpringSimulation(_spring, _x.value, i.toDouble(), velocity));
  }

  void _select(int i, {double velocity = 0}) {
    HapticFeedback.selectionClick();
    _springTo(i, velocity);
    if (i != widget.index) widget.onChanged(i);
  }

  double _pos(double dx) => (dx / _itemW - 0.5).clamp(-0.25, widget.tabs.length - 0.75).toDouble();

  @override
  Widget build(BuildContext context) {
    final n = widget.tabs.length;
    final width = (MediaQuery.sizeOf(context).width - 40).clamp(240.0, 400.0);
    _itemW = (width - 12) / n;
    return GestureDetector(
      onHorizontalDragStart: (d) {
        _dragging = true;
        _lift.forward();
        _x.stop();
        _x.value = _pos(d.localPosition.dx - 6);
      },
      onHorizontalDragUpdate: (d) {
        final before = _x.value.round();
        _x.value = _pos(d.localPosition.dx - 6);
        if (_x.value.round() != before) HapticFeedback.selectionClick();
      },
      onHorizontalDragEnd: (d) {
        _dragging = false;
        _lift.reverse();
        final v = d.velocity.pixelsPerSecond.dx / _itemW;
        final target = (_x.value + v * 0.08).round().clamp(0, n - 1).toInt();
        _select(target, velocity: v);
      },
      child: AnimatedBuilder(
        animation: Listenable.merge([_x, _lift]),
        builder: (context, _) {
          final x = _x.value;
          final vel = _x.velocity.abs();
          final lift = Curves.easeOut.transform(_lift.value);
          // the drop stretches with speed and squashes as it stretches
          final stretch = (vel / 9).clamp(0.0, 0.5).toDouble() + lift * 0.10;
          final dropW = _itemW * (1 + stretch);
          final dropH = (_h - 12) * (1 - stretch * 0.22) + lift * 6;
          return Transform.scale(
            scale: 1 + lift * 0.04,
            child: SizedBox(
              width: width,
              height: _h,
              child: Glass(
                radius: 100,
                tint: 0.09,
                blur: 30,
                child: Stack(clipBehavior: Clip.none, children: [
                  Positioned(
                    left: 6 + x * _itemW + (_itemW - dropW) / 2,
                    top: (_h - dropH) / 2,
                    width: dropW,
                    height: dropH,
                    child: _Drop(lift: lift),
                  ),
                  Row(children: [
                    const SizedBox(width: 6),
                    for (var i = 0; i < n; i++)
                      SizedBox(
                        width: _itemW,
                        child: _Item(
                          tab: widget.tabs[i],
                          near: (1 - (x - i).abs()).clamp(0.0, 1.0),
                          onTap: () => _select(i),
                        ),
                      ),
                  ]),
                ]),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Drop extends StatelessWidget {
  const _Drop({required this.lift});
  final double lift;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(100),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(100),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.white.withValues(alpha: 0.26 + lift * 0.08),
                Colors.white.withValues(alpha: 0.10 + lift * 0.06),
              ],
            ),
            border: Border.all(color: Colors.white.withValues(alpha: 0.30 + lift * 0.2), width: 0.8),
            boxShadow: [
              BoxShadow(color: Tokens.accent.withValues(alpha: 0.18 + lift * 0.2), blurRadius: 18 + lift * 10),
            ],
          ),
          // a specular highlight riding on top of the drop
          child: Align(
            alignment: const Alignment(-0.4, -0.75),
            child: FractionallySizedBox(
              widthFactor: 0.5,
              heightFactor: 0.22,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(100),
                  gradient: LinearGradient(colors: [Colors.white.withValues(alpha: 0.35), Colors.white.withValues(alpha: 0)]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item({required this.tab, required this.near, required this.onTap});
  final LiquidTab tab;
  final double near; // 1 when the drop sits on this item
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = Color.lerp(Tokens.faint, Tokens.ink, near)!;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Stack(clipBehavior: Clip.none, children: [
          Transform.scale(scale: 1 + near * 0.16, child: Icon(tab.icon, size: 23, color: color)),
          if (tab.badge > 0)
            Positioned(
              right: -9,
              top: -5,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                child: Container(
                  key: ValueKey(tab.badge),
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(color: Tokens.accent, borderRadius: BorderRadius.circular(10)),
                  child: Text('${tab.badge}', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Tokens.bg)),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 3),
        Text(tab.label,
            style: TextStyle(fontSize: 10.5, fontWeight: near > 0.5 ? FontWeight.w700 : FontWeight.w500, color: color)),
      ]),
    );
  }
}
