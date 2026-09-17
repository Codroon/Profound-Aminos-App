import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../../../core/domain/order_status.dart';
import '../../../../widgets/status_pill.dart';
import '../../../profile/presentation/widgets/brand_header.dart';

/// Three screens that say what the app is for, shown once after the first
/// sign-in and again from Settings → About.
///
/// Each slide is a title, two sentences, and a small drawing built from the
/// app's own parts — tiles, pills, an alert row — so the tour looks like the
/// app it introduces rather than stock illustration.
class IntroTourPage extends StatefulWidget {
  const IntroTourPage({super.key, required this.onDone});

  /// Called once, whether the tour was finished or skipped.
  final VoidCallback onDone;

  static Route<void> route({required VoidCallback onDone}) {
    return PageRouteBuilder<void>(
      fullscreenDialog: true,
      transitionDuration: const Duration(milliseconds: 320),
      reverseTransitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (_, __, ___) => IntroTourPage(onDone: onDone),
      transitionsBuilder: (_, animation, __, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween(
              begin: const Offset(0, 0.04),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  @override
  State<IntroTourPage> createState() => _IntroTourPageState();
}

class _IntroTourPageState extends State<IntroTourPage> {
  final PageController _controller = PageController();
  int _page = 0;
  bool _finished = false;

  static const int _count = 3;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _finish() {
    if (_finished) return;
    _finished = true;
    debugPrint('[Tour] finished on slide ${_page + 1}');
    widget.onDone();
    Navigator.of(context).pop();
  }

  void _next() {
    HapticFeedback.selectionClick();
    if (_page == _count - 1) {
      _finish();
      return;
    }
    _controller.nextPage(
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final last = _page == _count - 1;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _finish();
      },
      child: Scaffold(
        backgroundColor: t.background,
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 12, 0),
                child: Row(
                  children: [
                    const BrandMark(size: 30),
                    const Spacer(),
                    AnimatedOpacity(
                      duration: const Duration(milliseconds: 180),
                      opacity: last ? 0 : 1,
                      child: TextButton(
                        onPressed: last ? null : _finish,
                        style: TextButton.styleFrom(
                          foregroundColor: t.textSecondary,
                          textStyle: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        child: const Text('Skip'),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: PageView(
                  controller: _controller,
                  onPageChanged: (i) => setState(() => _page = i),
                  children: const [
                    _Slide(
                      title: 'Today, at a glance',
                      body:
                          'Revenue, orders and items sold for the store day, '
                          'with shipping and support beside them. Every screen '
                          'refreshes itself every ten seconds.',
                      drawing: _DashboardDrawing(),
                    ),
                    _Slide(
                      title: 'Shipments and customers',
                      body:
                          'Follow every order from paid to delivered, and '
                          'answer support conversations from the Richpanel '
                          'inbox — as yourself, with notes your customers '
                          'never see.',
                      drawing: _SupportDrawing(),
                    ),
                    _Slide(
                      title: 'Alerts that matter',
                      body:
                          'New orders, refunds, deliveries and customer '
                          'replies reach this phone as they happen. Choose '
                          'which ones in Settings.',
                      drawing: _AlertsDrawing(),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
                child: Row(
                  children: [
                    _Dots(count: _count, current: _page),
                    const Spacer(),
                    FilledButton(
                      onPressed: _next,
                      style: FilledButton.styleFrom(
                        backgroundColor: t.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 26,
                          vertical: 15,
                        ),
                        textStyle: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: AnimatedSize(
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOut,
                        child: Text(last ? 'Get started' : 'Next'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Slide extends StatelessWidget {
  const _Slide({
    required this.title,
    required this.body,
    required this.drawing,
  });

  final String title;
  final String body;
  final Widget drawing;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 560;
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight - 20),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: compact ? 220 : 300,
                  child: Center(child: drawing),
                ),
                SizedBox(height: compact ? 24 : 40),
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 27,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.6,
                    height: 1.15,
                    color: t.textPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  body,
                  style: TextStyle(
                    fontSize: 15.5,
                    height: 1.5,
                    color: t.textSecondary,
                  ),
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.current});

  final int count;
  final int current;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Row(
      children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOut,
            margin: const EdgeInsets.only(right: 6),
            width: i == current ? 22 : 7,
            height: 7,
            decoration: BoxDecoration(
              color:
                  i == current
                      ? t.primary
                      : t.textSecondary.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Drawings: the app's own surfaces, scaled down. No text that could go stale.
// ---------------------------------------------------------------------------

/// A framed stage with a soft brand glow behind whatever it holds.
class _Stage extends StatelessWidget {
  const _Stage({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: 280,
      height: 280,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(32),
        gradient: RadialGradient(
          radius: 0.9,
          colors: [
            t.primary.withValues(alpha: dark ? 0.28 : 0.16),
            t.primary.withValues(alpha: 0),
          ],
        ),
      ),
      child: child,
    );
  }
}

/// One dashboard tile: a label bar, a figure bar, and optionally a sparkline.
class _Tile extends StatelessWidget {
  const _Tile({
    required this.width,
    required this.height,
    this.accent,
    this.spark = false,
  });

  final double width;
  final double height;
  final Color? accent;
  final bool spark;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = accent ?? t.primary;
    return Container(
      width: width,
      height: height,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: t.border.withValues(alpha: dark ? 0.6 : 0.8)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.35 : 0.06),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Bar(
            width: 34,
            height: 6,
            color: t.textSecondary.withValues(alpha: 0.45),
          ),
          const SizedBox(height: 10),
          _Bar(width: width * 0.55, height: 12, color: t.textPrimary),
          if (spark) ...[
            const Spacer(),
            SizedBox(
              height: 34,
              width: double.infinity,
              child: CustomPaint(painter: _SparkPainter(color)),
            ),
          ],
        ],
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.width, required this.height, required this.color});

  final double width;
  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(height / 2),
      ),
    );
  }
}

class _SparkPainter extends CustomPainter {
  const _SparkPainter(this.color);

  final Color color;

  static const List<double> _points = [
    0.55,
    0.62,
    0.48,
    0.70,
    0.58,
    0.80,
    0.66,
    0.90,
    0.78,
    1.0,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path();
    for (var i = 0; i < _points.length; i++) {
      final x = size.width * i / (_points.length - 1);
      final y = size.height * (1 - _points[i] * 0.9);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    final fill =
        Path.from(path)
          ..lineTo(size.width, size.height)
          ..lineTo(0, size.height)
          ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.35), color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    final end = Offset(size.width, size.height * (1 - _points.last * 0.9));
    canvas.drawCircle(end, 3.2, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_SparkPainter old) => old.color != color;
}

class _DashboardDrawing extends StatelessWidget {
  const _DashboardDrawing();

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return _Stage(
      child: SizedBox(
        width: 232,
        height: 200,
        child: Stack(
          children: [
            const Positioned(
              left: 0,
              top: 0,
              child: _Tile(width: 232, height: 104, spark: true),
            ),
            Positioned(
              left: 0,
              top: 116,
              child: _Tile(width: 110, height: 84, accent: t.success),
            ),
            Positioned(
              left: 122,
              top: 116,
              child: _Tile(width: 110, height: 84, accent: t.info),
            ),
          ],
        ),
      ),
    );
  }
}

class _SupportDrawing extends StatelessWidget {
  const _SupportDrawing();

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    Widget bubble({
      required bool mine,
      required double width,
      required List<double> lines,
    }) {
      return Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          width: width,
          padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
          decoration: BoxDecoration(
            color: mine ? t.primary : t.surface,
            border:
                mine
                    ? null
                    : Border.all(
                      color: t.border.withValues(alpha: dark ? 0.6 : 0.8),
                    ),
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(16),
              topRight: const Radius.circular(16),
              bottomLeft: Radius.circular(mine ? 16 : 4),
              bottomRight: Radius.circular(mine ? 4 : 16),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < lines.length; i++) ...[
                if (i > 0) const SizedBox(height: 6),
                _Bar(
                  width: (width - 24) * lines[i],
                  height: 6,
                  color:
                      mine
                          ? Colors.white.withValues(alpha: 0.85)
                          : t.textSecondary.withValues(alpha: 0.5),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return _Stage(
      child: SizedBox(
        width: 236,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Three pills can outgrow the stage on a narrow phone; scale
            // them down together rather than let one wrap.
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: const [
                  StatusPill(label: 'Paid', tone: StatusTone.progress),
                  SizedBox(width: 8),
                  StatusPill(label: 'In transit', tone: StatusTone.waiting),
                  SizedBox(width: 8),
                  StatusPill(label: 'Delivered', tone: StatusTone.positive),
                ],
              ),
            ),
            const SizedBox(height: 22),
            bubble(mine: false, width: 176, lines: const [1, 0.72]),
            const SizedBox(height: 10),
            bubble(mine: true, width: 150, lines: const [1, 0.5]),
            const SizedBox(height: 10),
            bubble(mine: false, width: 120, lines: const [0.8]),
          ],
        ),
      ),
    );
  }
}

class _AlertsDrawing extends StatelessWidget {
  const _AlertsDrawing();

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final brightness = Theme.of(context).brightness;
    final dark = brightness == Brightness.dark;
    Widget row(IconData icon, StatusTone tone, double titleWidth, bool unread) {
      final colors = StatusPill.colorsFor(tone, brightness);
      return Container(
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: t.border.withValues(alpha: dark ? 0.6 : 0.8),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.3 : 0.05),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: colors.bg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 17, color: colors.fg),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Bar(width: titleWidth, height: 8, color: t.textPrimary),
                  const SizedBox(height: 6),
                  _Bar(
                    width: 120,
                    height: 6,
                    color: t.textSecondary.withValues(alpha: 0.45),
                  ),
                ],
              ),
            ),
            if (unread)
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: t.primary,
                  shape: BoxShape.circle,
                ),
              ),
          ],
        ),
      );
    }

    return _Stage(
      child: SizedBox(
        width: 240,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            row(Icons.shopping_bag_outlined, StatusTone.progress, 96, true),
            const SizedBox(height: 10),
            row(
              Icons.check_circle_outline_rounded,
              StatusTone.positive,
              72,
              true,
            ),
            const SizedBox(height: 10),
            row(Icons.undo_rounded, StatusTone.danger, 84, false),
          ],
        ),
      ),
    );
  }
}
