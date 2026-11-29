// Motion that follows the finger: a page route you can drag back from
// anywhere (not just the edge), with the page underneath sliding in parallax
// and dimming; and list items that sink into depth as they leave the screen.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

class ElasticRoute<T> extends PageRoute<T> {
  ElasticRoute({required this.builder, super.settings});
  final WidgetBuilder builder;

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
    if (c != null) c.value = (c.value - fraction).clamp(0.0, 1.0);
  }

  void _dragEnd(double velocity) {
    final c = controller!;
    final nav = navigator!;
    // flicked right, or let go past ~40%: leave; otherwise spring back
    final leave = velocity > 0.9 || (c.value < 0.6 && velocity > -0.9);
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
    // while the finger drives it the page tracks 1:1; otherwise it eases
    final enter =
        gesture ? animation : CurvedAnimation(parent: animation, curve: Curves.fastEaseInToSlowEaseOut, reverseCurve: Curves.easeInCubic);
    final under = gesture ? secondaryAnimation : CurvedAnimation(parent: secondaryAnimation, curve: Curves.fastEaseInToSlowEaseOut);
    return AnimatedBuilder(
      animation: Listenable.merge([enter, under]),
      builder: (context, _) {
        final w = MediaQuery.sizeOf(context).width;
        final t = enter.value; // 0 → off to the right, 1 → in place
        final cover = under.value; // 1 → another page sits on top of this one
        return Transform.translate(
          offset: Offset(-w * 0.3 * cover, 0),
          child: Stack(children: [
            Transform.translate(
              offset: Offset(w * (1 - t), 0),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.45 * t), blurRadius: 30, offset: const Offset(-8, 0))],
                ),
                child: _BackDrag(route: this, child: child),
              ),
            ),
            if (cover > 0) Positioned.fill(child: IgnorePointer(child: ColoredBox(color: Colors.black.withValues(alpha: 0.38 * cover)))),
          ]),
        );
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
