// Motion that follows the finger: pages grow out of the card you tapped and
// shrink back into it (drag from anywhere to close), and list items sink into
// depth as they leave the screen.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

/// The on-screen rectangle of [context]'s widget (the tapped card).
Rect? rectOf(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize || !box.attached) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// A page that grows out of the card you tapped and shrinks back into it
/// when it closes — like opening an app from the home screen. Drag it from
/// anywhere to shrink it back with your finger.
class ElasticRoute<T> extends PageRoute<T> {
  ElasticRoute({required this.builder, this.origin, super.settings});
  final WidgetBuilder builder;
  final Rect? origin;

  @override
  Color? get barrierColor => null;
  @override
  String? get barrierLabel => null;
  @override
  bool get maintainState => true;
  @override
  bool get opaque => true;
  @override
  Duration get transitionDuration => const Duration(milliseconds: 560);
  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 420);

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) => builder(context);

  // ---- the back drag ----

  bool get _canDrag => isCurrent && !isFirst && !(navigator?.userGestureInProgress ?? true) && !willHandlePopInternally;

  void _dragStart() => navigator?.didStartUserGesture();

  void _dragUpdate(double fraction) {
    final c = controller;
    // resistance: the page shrinks slower than the finger moves
    if (c != null) c.value = (c.value - fraction * 0.55).clamp(0.0, 1.0);
  }

  void _dragEnd(double velocity) {
    final c = controller!;
    final nav = navigator!;
    // flicked right, or let go past ~40%: leave; otherwise spring back
    final leave = velocity > 0.7 || (c.value < 0.8 && velocity > -0.7);
    if (leave) {
      HapticFeedback.lightImpact();
      nav.pop();
      if (c.isAnimating) {
        void done(AnimationStatus s) {
          if (s == AnimationStatus.dismissed || s == AnimationStatus.completed) {
            nav.didStopUserGesture();
            c.removeStatusListener(done);
          }
        }

        c.addStatusListener(done);
      } else {
        nav.didStopUserGesture();
      }
    } else {
      final sim = SpringSimulation(const SpringDescription(mass: 1, stiffness: 420, damping: 30), c.value, 1, -velocity);
      c.animateWith(sim).whenCompleteOrCancel(nav.didStopUserGesture);
    }
  }

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
    final gesture = navigator?.userGestureInProgress ?? false;
    // the finger drives it 1:1; otherwise a soft spring-like ease
    final enter = gesture ? animation : CurvedAnimation(parent: animation, curve: Curves.easeOutQuart, reverseCurve: Curves.easeInOutCubic);
    final under = CurvedAnimation(parent: secondaryAnimation, curve: Curves.easeOutCubic);
    return AnimatedBuilder(
      animation: Listenable.merge([enter, under]),
      builder: (context, _) {
        final size = MediaQuery.sizeOf(context);
        final full = Offset.zero & size;
        final t = enter.value.clamp(0.0, 1.0);
        // from the card (or a small centred card when the origin is unknown)
        final from = origin ?? Rect.fromCenter(center: full.center, width: size.width * 0.6, height: size.height * 0.4);
        final s0 = (from.width / size.width).clamp(0.2, 1.0);
        final scale = s0 + (1 - s0) * t;
        final center = Offset.lerp(from.center, full.center, t)!;
        final radius = 28 * (1 - t) / scale;
        // a page covered by another one sinks back a little and dims
        final cover = under.value;
        Widget page = _BackDrag(route: this, child: child);
        page = ClipRRect(borderRadius: BorderRadius.circular(radius), child: page);
        page = Opacity(opacity: (t * 2.2).clamp(0.0, 1.0), child: page);
        page = Transform(
          transform: Matrix4.identity()
            ..translateByDouble(center.dx - full.center.dx, center.dy - full.center.dy, 0, 1)
            ..translateByDouble(full.center.dx, full.center.dy, 0, 1)
            ..scaleByDouble(scale * (1 - cover * 0.06), scale * (1 - cover * 0.06), 1, 1)
            ..translateByDouble(-full.center.dx, -full.center.dy, 0, 1),
          child: page,
        );
        return Stack(children: [
          page,
          if (cover > 0) Positioned.fill(child: IgnorePointer(child: ColoredBox(color: Colors.black.withValues(alpha: 0.35 * cover)))),
        ]);
      },
    );
  }
}

class _BackDrag extends StatefulWidget {
  const _BackDrag({required this.route, required this.child});
  final ElasticRoute<dynamic> route;
  final Widget child;

  @override
  State<_BackDrag> createState() => _BackDragState();
}

class _BackDragState extends State<_BackDrag> {
  bool _on = false;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (d) {
        _on = widget.route._canDrag;
        if (_on) widget.route._dragStart();
      },
      onHorizontalDragUpdate: (d) {
        if (_on) widget.route._dragUpdate((d.primaryDelta ?? 0) / w);
      },
      onHorizontalDragEnd: (d) {
        if (!_on) return;
        _on = false;
        widget.route._dragEnd((d.primaryVelocity ?? 0) / w);
      },
      onHorizontalDragCancel: () {
        if (!_on) return;
        _on = false;
        widget.route._dragEnd(0);
      },
      child: widget.child,
    );
  }
}

/// Sinks a list item into depth as it reaches the top of the screen: it
/// shrinks a little, fades and tilts back, like cards sliding under glass.
class Depth extends StatefulWidget {
  const Depth({super.key, required this.child, this.top = 90});
  final Widget child;
  final double top; // where the effect ends (below the status/title bar)

  @override
  State<Depth> createState() => _DepthState();
}

class _DepthState extends State<Depth> {
  ScrollPosition? _pos;
  double _t = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _pos?.removeListener(_update);
    _pos = Scrollable.maybeOf(context)?.position;
    _pos?.addListener(_update);
    WidgetsBinding.instance.addPostFrameCallback((_) => _update());
  }

  @override
  void dispose() {
    _pos?.removeListener(_update);
    super.dispose();
  }

  void _update() {
    if (!mounted) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || !box.attached) return;
    final y = box.localToGlobal(Offset.zero).dy;
    // 0 while well inside the screen, 1 once fully under the top bar
    final t = ((widget.top + box.size.height * 0.6 - y) / (box.size.height * 0.9 + 1)).clamp(0.0, 1.0);
    if ((t - _t).abs() > 0.01) setState(() => _t = t);
  }

  @override
  Widget build(BuildContext context) {
    if (_t == 0) return widget.child;
    final e = Curves.easeIn.transform(_t);
    return Opacity(
      opacity: 1 - e * 0.75,
      child: Transform(
        alignment: Alignment.bottomCenter,
        transform: Matrix4.identity()
          ..setEntry(3, 2, 0.0015)
          ..rotateX(e * math.pi / 14)
          ..multiply(Matrix4.diagonal3Values(1 - e * 0.08, 1 - e * 0.08, 1)),
        child: widget.child,
      ),
    );
  }
}
