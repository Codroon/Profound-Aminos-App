import 'dart:async';

import 'package:flutter/material.dart';

import '../core/utils/app_logger.dart';

/// Marks a bottom-navigation tab so widgets inside it can tell whether it is
/// the one on screen.
///
/// The tab shell keeps every tab alive in an `IndexedStack`, so "this widget
/// is mounted" says nothing about visibility. The shell wraps each tab in a
/// [TabSlot] and updates [current]; [AutoRefresh] reads it to stay quiet on
/// the four tabs nobody is looking at.
class TabSlot extends InheritedNotifier<ValueNotifier<int>> {
  const TabSlot({
    super.key,
    required this.index,
    required ValueNotifier<int> current,
    required super.child,
  }) : super(notifier: current);

  final int index;

  /// True when this slot is the selected tab; registers a dependency so the
  /// caller rebuilds on a tab switch. Widgets outside any tab shell (pushed
  /// routes) count as visible.
  static bool isActive(BuildContext context) {
    final slot = context.dependOnInheritedWidgetOfExactType<TabSlot>();
    return slot == null || slot.notifier!.value == slot.index;
  }

  /// Same answer without registering a dependency — for checks made outside
  /// build, such as from a timer.
  static bool isActiveNow(BuildContext context) {
    final slot = context.getInheritedWidgetOfExactType<TabSlot>();
    return slot == null || slot.notifier!.value == slot.index;
  }
}

/// Re-runs [onRefresh] every [interval] while its screen is the one being
/// looked at.
///
/// "Looked at" means all of: the app is in the foreground, the screen's tab is
/// selected, and no sheet or page is on top of it. A tick that arrives while
/// a previous refresh is still running is skipped rather than queued, and the
/// first tick is one interval after appearing — the screen's own initial load
/// covers the start.
///
/// A tick that fires while the screen is hidden marks it stale, and the screen
/// catches up the moment it is shown again — so switching tabs never shows
/// figures older than the interval promises. Counting missed ticks rather
/// than reading the clock keeps this honest when the app was suspended.
///
/// The refresh itself is the screen's business: it should update in place
/// (no shimmer, no scroll reset), which is why the callback is a plain future
/// and not a bloc event this widget knows about. Screens with long lists
/// refresh only while scrolled to the top, so nobody's place jumps.
class AutoRefresh extends StatefulWidget {
  const AutoRefresh({
    super.key,
    required this.onRefresh,
    required this.child,
    this.tag = 'screen',
    this.interval = defaultInterval,
    this.enabled = true,
  });

  /// Names the screen in the log, so a tick can be told from a user's pull.
  final String tag;

  /// One place to tune how live the app feels. Ten seconds reads as live;
  /// five doubles the load on the store's API for no visible difference.
  static const Duration defaultInterval = Duration(seconds: 10);

  final Future<void> Function() onRefresh;
  final Widget child;
  final Duration interval;
  final bool enabled;

  @override
  State<AutoRefresh> createState() => _AutoRefreshState();
}

class _AutoRefreshState extends State<AutoRefresh> with WidgetsBindingObserver {
  Timer? _timer;
  bool _inFlight = false;
  bool _resumed = true;

  /// A tick came due while the screen wasn't being looked at.
  bool _stale = false;
  ModalRoute<dynamic>? _route;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _resumed = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _start();
  }

  @override
  void didUpdateWidget(covariant AutoRefresh oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.interval != widget.interval ||
        oldWidget.enabled != widget.enabled) {
      _start();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    // Registers the TabSlot dependency, so a tab switch rebuilds us and we can
    // catch up if this screen missed a tick while hidden.
    if (TabSlot.isActive(context)) _catchUpIfStale();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (resumed && !_resumed) {
      _resumed = true;
      _catchUpIfStale();
    } else {
      _resumed = resumed;
    }
  }

  void _start() {
    _timer?.cancel();
    if (!widget.enabled) return;
    _timer = Timer.periodic(widget.interval, (_) => _tick());
  }

  bool get _visible {
    if (!mounted || !_resumed) return false;
    if (!TabSlot.isActiveNow(context)) return false;
    // A bottom sheet or a pushed page is a route on top of this one; don't
    // change figures under a sheet someone is reading.
    return _route?.isCurrent ?? true;
  }

  void _catchUpIfStale() {
    if (!_stale) return;
    // Next frame: dependencies may still be settling during this build.
    WidgetsBinding.instance.addPostFrameCallback((_) => _tick());
  }

  Future<void> _tick() async {
    if (!widget.enabled || _inFlight) return;
    if (!_visible) {
      _stale = true;
      return;
    }
    _inFlight = true;
    _stale = false;
    AppLog.refresh(widget.tag, 'auto refresh');
    try {
      await widget.onRefresh();
    } catch (_) {
      // The screen shows its own errors; a background tick stays silent.
    } finally {
      _inFlight = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
