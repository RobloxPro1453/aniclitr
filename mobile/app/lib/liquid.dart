// The floating tab bar: a liquid-glass capsule whose selection is a lens of
// glass on a spring. The lens magnifies what is under it, stretches with
// speed, squashes, overshoots and settles; you can drag it across the bar.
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
  static const _spring = SpringDescription(mass: 1, stiffness: 380, damping: 21);
  static const _h = 66.0;
  static const _inset = 5.0;

  late final AnimationController _x = AnimationController.unbounded(vsync: this, value: widget.index.toDouble());
  late final AnimationController _lift = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));
  double _itemW = 1;
  bool _dragging = false;

  @override
  void didUpdateWidget(LiquidTabBar old) {
    super.didUpdateWidget(old);
    if (!_dragging && (_x.value - widget.index).abs() > 0.001 && !_x.isAnimating) {
      _springTo(widget.index, 0);
    }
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
    widget.onChanged(i);
  }

  double _pos(double dx) => (dx / _itemW - 0.5).clamp(-0.3, widget.tabs.length - 0.7).toDouble();

  void _endDrag(double velocity) {
    if (!_dragging) return;
    _dragging = false;
    _lift.reverse();
    final n = widget.tabs.length;
    final target = (_x.value + velocity * 0.08).round().clamp(0, n - 1).toInt();
    _select(target, velocity: velocity);
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.tabs.length;
    final width = (MediaQuery.sizeOf(context).width - 36).clamp(260.0, 420.0).toDouble();
    _itemW = (width - _inset * 2) / n;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (d) {
        _dragging = true;
        _lift.forward();
        _x.stop();
        _x.value = _pos(d.localPosition.dx - _inset);
      },
      onHorizontalDragUpdate: (d) {
        final before = _x.value.round();
        _x.value = _pos(d.localPosition.dx - _inset);
        if (_x.value.round() != before) HapticFeedback.selectionClick();
      },
      onHorizontalDragEnd: (d) => _endDrag(d.velocity.pixelsPerSecond.dx / _itemW),
      onHorizontalDragCancel: () => _endDrag(0),
      child: AnimatedBuilder(
        animation: Listenable.merge([_x, _lift]),
        builder: (context, _) {
          final x = _x.value;
          final vel = _x.velocity.abs();
          final lift = Curves.easeOut.transform(_lift.value);
          // the lens stretches with speed and squashes as it stretches
          final stretch = (vel / 10).clamp(0.0, 0.45).toDouble() + lift * 0.12;
          final lensW = _itemW * (1 + stretch);
          final lensH = (_h - _inset * 2) * (1 - stretch * 0.2) + lift * 8;
          final lensLeft = _inset + x * _itemW + (_itemW - lensW) / 2;
          final lensTop = (_h - lensH) / 2;
          Widget row(bool lens) => Row(children: [
                const SizedBox(width: _inset),
                for (var i = 0; i < n; i++)
                  SizedBox(
                    width: _itemW,
                    height: _h,
                    child: _Item(
                      tab: widget.tabs[i],
                      near: (1 - (x - i).abs()).clamp(0.0, 1.0).toDouble(),
                      lens: lens,
                      onTap: lens ? null : () => _select(i),
                    ),
                  ),
              ]);
          return Transform.scale(
            scale: 1 + lift * 0.035,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(100),
                boxShadow: const [
                  BoxShadow(color: Color(0x66000000), blurRadius: 30, offset: Offset(0, 12)),
                ],
              ),
              child: SizedBox(
                width: width,
                height: _h,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(100),
                  child: Stack(clipBehavior: Clip.none, children: [
                    // the glass body
                    Positioned.fill(
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                        child: const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0x2EFFFFFF), Color(0x14FFFFFF), Color(0x1FFFFFFF)],
                              stops: [0, 0.6, 1],
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _BarRim()))),
                    row(false),
                    // the lens: blurs what is under it and draws it again, bigger
                    Positioned(
                      left: lensLeft,
                      top: lensTop,
                      width: lensW,
                      height: lensH,
                      child: IgnorePointer(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(100),
                          child: Stack(clipBehavior: Clip.hardEdge, children: [
                            Positioned.fill(
                              child: BackdropFilter(
                                filter: ImageFilter.blur(sigmaX: 7, sigmaY: 7),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        Colors.white.withValues(alpha: 0.30 + lift * 0.08),
                                        Colors.white.withValues(alpha: 0.12 + lift * 0.06),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              left: -lensLeft,
                              top: -lensTop,
                              width: width,
                              height: _h,
                              child: Transform(
                                transform: Matrix4.identity()
                                  ..translateByDouble(lensLeft + lensW / 2, _h / 2, 0, 1)
                                  ..scaleByDouble(1.16 + lift * 0.06, 1.16 + lift * 0.06, 1, 1)
                                  ..translateByDouble(-(lensLeft + lensW / 2), -_h / 2, 0, 1),
                                child: row(true),
                              ),
                            ),
                            Positioned.fill(child: CustomPaint(painter: _LensRim(lift))),
                          ]),
                        ),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Light on the bar's top edge, a little shade at the bottom: thickness.
class _BarRim extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(size.height / 2)).deflate(0.6);
    canvas.drawRRect(
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x99FFFFFF), Color(0x1AFFFFFF), Color(0x0DFFFFFF), Color(0x40FFFFFF)],
          stops: [0, 0.35, 0.7, 1],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(_BarRim old) => false;
}

/// The lens edge: a bright curved rim and a specular streak.
class _LensRim extends CustomPainter {
  _LensRim(this.lift);
  final double lift;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final r = RRect.fromRectAndRadius(rect, Radius.circular(size.height / 2)).deflate(0.6);
    canvas.drawRRect(
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.85),
            Colors.white.withValues(alpha: 0.15),
            Colors.white.withValues(alpha: 0.10),
            Colors.white.withValues(alpha: 0.55),
          ],
          stops: const [0, 0.35, 0.65, 1],
        ).createShader(rect),
    );
    // inner shade at the bottom: the lens looks round, not flat
    canvas.drawRRect(
      r.deflate(1.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5)
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00000000), Color(0x33000000)],
        ).createShader(rect),
    );
    // specular streak
    final streak = Rect.fromLTWH(size.width * 0.16, size.height * 0.10, size.width * 0.42, size.height * 0.16);
    canvas.drawRRect(
      RRect.fromRectAndRadius(streak, Radius.circular(streak.height)),
      Paint()
        ..shader = LinearGradient(colors: [
          Colors.white.withValues(alpha: 0.55 + lift * 0.2),
          Colors.white.withValues(alpha: 0),
        ]).createShader(streak),
    );
  }

  @override
  bool shouldRepaint(_LensRim old) => old.lift != lift;
}

class _Item extends StatelessWidget {
  const _Item({required this.tab, required this.near, required this.lens, required this.onTap});
  final LiquidTab tab;
  final double near; // 1 when the lens sits on this item
  final bool lens; // drawn inside the lens (magnified copy)
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = lens ? Tokens.ink : Color.lerp(Tokens.faint, Tokens.sub, near)!;
    final body = Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      Stack(clipBehavior: Clip.none, children: [
        Icon(tab.icon, size: 23, color: color),
        if (tab.badge > 0)
          Positioned(
            right: -9,
            top: -5,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(color: Tokens.accent, borderRadius: BorderRadius.circular(10)),
              child: Text('${tab.badge}', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Tokens.bg)),
            ),
          ),
      ]),
      const SizedBox(height: 3),
      Text(tab.label,
          maxLines: 1,
          overflow: TextOverflow.fade,
          softWrap: false,
          style: TextStyle(fontSize: 10.5, fontWeight: lens ? FontWeight.w700 : FontWeight.w500, color: color)),
    ]);
    if (onTap == null) return body;
    return GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: body);
  }
}
