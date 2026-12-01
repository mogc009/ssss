import 'package:flutter/material.dart';
import 'brand_icons.dart';

/// True while the in-app browser wants the header and bottom bar out of the way.
final ValueNotifier<bool> chromeHidden = ValueNotifier<bool>(false);

/// Momentum scrolling with a soft bounce on every list.
class SmoothScrollBehavior extends MaterialScrollBehavior {
  const SmoothScrollBehavior();
  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics(), decelerationRate: ScrollDecelerationRate.normal);
  @override
  Widget buildOverscrollIndicator(BuildContext context, Widget child, ScrollableDetails details) => child;
}

/// Pages fade in while rising slightly.
class SmoothPageTransitions extends PageTransitionsBuilder {
  const SmoothPageTransitions();
  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(curved), child: child),
    );
  }
}

/// One-off entrance: fade and slide up, staggered by [order].
class FadeSlideIn extends StatelessWidget {
  final Widget child;
  final int order;
  const FadeSlideIn({super.key, required this.child, this.order = 0});
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: 280 + order * 70),
        curve: Curves.easeOutCubic,
        child: child,
        builder: (_, v, c) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 18 * (1 - v)), child: c)),
      );
}

/// Shrinks a little while pressed.
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  const Pressable({super.key, required this.child, this.onTap});
  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;
  void _set(bool v) {
    if (mounted) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _set(true),
        onTapUp: (_) => _set(false),
        onTapCancel: () => _set(false),
        onTap: widget.onTap,
        child: AnimatedScale(scale: _down ? 0.96 : 1, duration: const Duration(milliseconds: 110), curve: Curves.easeOut, child: widget.child),
      );
}

/// Smoothly collapses a header (alignment bottom) or a bottom bar (alignment top).
class Collapsible extends StatelessWidget {
  final bool hidden;
  final Alignment alignment;
  final Widget child;
  const Collapsible({super.key, required this.hidden, required this.child, this.alignment = Alignment.topCenter});
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(end: hidden ? 0 : 1),
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeInOutCubic,
        child: child,
        builder: (_, v, c) => ClipRect(
          child: Align(alignment: alignment, heightFactor: v, child: Opacity(opacity: v.clamp(0.0, 1.0).toDouble(), child: c)),
        ),
      );
}

/// Small animated bars that dance while something is playing.
class EqualizerBars extends StatefulWidget {
  final bool playing;
  final Color color;
  final int bars;
  final double height;
  const EqualizerBars({super.key, required this.playing, required this.color, this.bars = 5, this.height = 18});
  @override
  State<EqualizerBars> createState() => _EqualizerBarsState();
}

class _EqualizerBarsState extends State<EqualizerBars> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  @override
  void initState() {
    super.initState();
    if (widget.playing) _c.repeat();
  }

  @override
  void didUpdateWidget(covariant EqualizerBars old) {
    super.didUpdateWidget(old);
    if (widget.playing && !_c.isAnimating) _c.repeat();
    if (!widget.playing && _c.isAnimating) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, __) => SizedBox(
            height: widget.height,
            child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (var i = 0; i < widget.bars; i++)
                Container(
                  width: 3,
                  height: widget.height * _level(i),
                  margin: const EdgeInsets.symmetric(horizontal: 1.5),
                  decoration: BoxDecoration(color: widget.color, borderRadius: BorderRadius.circular(2)),
                ),
            ]),
          ),
        ),
      );

  double _level(int i) {
    // Triangle waves with different phases: cheap and lively.
    final t = (_c.value * (i.isEven ? 2 : 3) + i * 0.23) % 1.0;
    final wave = t < 0.5 ? t * 2 : (1 - t) * 2;
    return widget.playing ? 0.25 + 0.75 * wave : 0.25;
  }
}

/// Animated opening screen laid over the app while it warms up underneath.
class IntroGate extends StatefulWidget {
  final Widget child;
  const IntroGate({super.key, required this.child});
  @override
  State<IntroGate> createState() => _IntroGateState();
}

class _IntroGateState extends State<IntroGate> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _c.forward().whenComplete(() {
      if (mounted) setState(() => _done = true);
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  double _part(double from, double to, [Curve curve = Curves.easeOutCubic]) =>
      curve.transform(((_c.value - from) / (to - from)).clamp(0.0, 1.0).toDouble());

  @override
  Widget build(BuildContext context) {
    return Stack(textDirection: TextDirection.rtl, fit: StackFit.expand, children: [
      widget.child,
      if (!_done)
        AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final mark = _part(0, 0.42, Curves.easeOutBack);
            final word = _part(0.22, 0.58);
            final ring = _part(0.08, 0.7);
            final exit = _part(0.78, 1, Curves.easeIn);
            return IgnorePointer(
              ignoring: exit > 0.5,
              child: Opacity(
                opacity: 1 - exit,
                child: Material(
                  color: const Color(0xFF181A20),
                  child: Center(
                    child: Transform.scale(
                      scale: 1 + exit * 0.12,
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        SizedBox(
                          width: 190,
                          height: 190,
                          child: Stack(alignment: Alignment.center, children: [
                            for (final k in const [0.0, 0.35])
                              Opacity(
                                opacity: ((1 - ring) * (ring > k ? 0.8 : 0)).clamp(0.0, 1.0).toDouble(),
                                child: Container(
                                  width: 96 + 94 * ((ring - k).clamp(0.0, 1.0).toDouble()),
                                  height: 96 + 94 * ((ring - k).clamp(0.0, 1.0).toDouble()),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(color: const Color(0xFFFCD535), width: 2),
                                  ),
                                ),
                              ),
                            Transform.scale(scale: mark, child: const BrandMark(size: 96)),
                          ]),
                        ),
                        Opacity(
                          opacity: word,
                          child: Transform.translate(
                            offset: Offset(0, 16 * (1 - word)),
                            child: const Column(children: [
                              Text('ibetoo',
                                  textDirection: TextDirection.ltr,
                                  style: TextStyle(fontFamily: 'IBMPlex', fontSize: 34, fontWeight: FontWeight.w700, color: Colors.white, letterSpacing: 1)),
                              SizedBox(height: 4),
                              Text('حمّل واستمتع',
                                  textDirection: TextDirection.rtl,
                                  style: TextStyle(fontFamily: 'IBMPlex', fontSize: 14, color: Color(0xFFB7BDC6))),
                            ]),
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
    ]);
  }
}
