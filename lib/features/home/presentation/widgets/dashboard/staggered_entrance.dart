import 'package:flutter/material.dart';

/// Fades and lifts one dashboard tile into place during the load moment.
///
/// Every tile listens to the same [controller], each taking a later slice of
/// its timeline, so the cascade reads as a single gesture rather than several
/// separate animations. Once the controller has completed — the intro has
/// already played this session — tiles simply render in place.
class StaggeredEntrance extends StatefulWidget {
  const StaggeredEntrance({
    super.key,
    required this.controller,
    required this.index,
    required this.child,
    this.count = 6,
  });

  final Animation<double> controller;

  /// Position in the cascade, from 0.
  final int index;

  /// How many tiles share the timeline, so the last one still finishes on time.
  final int count;

  final Widget child;

  @override
  State<StaggeredEntrance> createState() => _StaggeredEntranceState();
}

class _StaggeredEntranceState extends State<StaggeredEntrance> {
  /// Created once, not per build: a CurvedAnimation registers a listener on
  /// its parent, so building a fresh one on every rebuild would stack
  /// listeners on the shared controller.
  late CurvedAnimation _curve;
  late Animation<Offset> _slide;

  // Each tile moves over 55% of the timeline, staggered across the remainder.
  static const double _span = 0.55;

  @override
  void initState() {
    super.initState();
    _build();
  }

  @override
  void didUpdateWidget(StaggeredEntrance oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        oldWidget.index != widget.index ||
        oldWidget.count != widget.count) {
      _curve.dispose();
      _build();
    }
  }

  void _build() {
    final count = widget.count < 1 ? 1 : widget.count;
    final start = (widget.index.clamp(0, count - 1) / count) * (1 - _span);
    _curve = CurvedAnimation(
      parent: widget.controller,
      curve: Interval(start, start + _span, curve: Curves.easeOutCubic),
    );
    _slide = Tween<Offset>(
      begin: const Offset(0, 0.06),
      end: Offset.zero,
    ).animate(_curve);
  }

  @override
  void dispose() {
    _curve.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _curve,
      child: SlideTransition(position: _slide, child: widget.child),
    );
  }
}
