import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../../profile/presentation/widgets/brand_header.dart';

/// Three screens that say what the app is for, shown once after the first
/// sign-in and again from Settings → About.
///
/// Each slide is a title, two sentences, and the real screen it talks
/// about, cropped into a frame.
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
                      drawing: _Screen('assets/tour/dashboard.png'),
                    ),
                    _Slide(
                      title: 'Shipments and customers',
                      body:
                          'Follow every order from paid to delivered, and '
                          'answer support conversations from the Richpanel '
                          'inbox as yourself, with private notes your '
                          'customers never see.',
                      drawing: _Screen('assets/tour/support.png'),
                    ),
                    _Slide(
                      title: 'Alerts that matter',
                      body:
                          'New orders, refunds, deliveries and customer '
                          'replies reach this phone as they happen. Choose '
                          'which ones in Settings.',
                      drawing: _Screen('assets/tour/alerts.png'),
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

/// A real screen of the app, cropped into a rounded frame with a soft glow.
///
/// Sized for the slide's 300 px stage and scaled down when the phone is
/// short, so nothing overflows.
class _Screen extends StatelessWidget {
  const _Screen(this.asset);

  final String asset;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Container(
        width: 250,
        height: 300,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          border: Border.all(
            color: t.border.withValues(alpha: dark ? 0.7 : 0.9),
            width: 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: t.primary.withValues(alpha: dark ? 0.35 : 0.22),
              blurRadius: 48,
              spreadRadius: 2,
              offset: const Offset(0, 12),
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.45 : 0.12),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Image.asset(
          asset,
          fit: BoxFit.cover,
          alignment: Alignment.topCenter,
          filterQuality: FilterQuality.medium,
        ),
      ),
    );
  }
}
