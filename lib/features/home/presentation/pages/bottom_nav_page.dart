import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:woo_management_app/core/theme/app_colors.dart';
import 'package:woo_management_app/features/support/presentation/pages/support_inbox_page.dart';
import 'package:woo_management_app/features/shipping/bloc/shipping_bloc.dart';
import 'package:woo_management_app/features/shipping/presentation/pages/shipping_dashboard_page.dart';
import 'package:woo_management_app/widgets/app_reusable_text.dart';
import 'package:woo_management_app/widgets/auto_refresh.dart';
import 'package:woo_management_app/core/di/injection_container.dart';
import 'package:woo_management_app/features/onboarding/data/tour_store.dart';
import 'package:woo_management_app/features/onboarding/presentation/pages/intro_tour_page.dart';

import '../../../profile/presentation/pages/settings_page.dart';
import 'package:woo_management_app/features/notifications/presentation/pages/notifications_screen.dart';
import 'package:woo_management_app/features/notifications/bloc/notifications_bloc.dart';
import 'home_page.dart';
import 'package:woo_management_app/core/services/push_notification_service.dart';

class BottomNavScreen extends StatefulWidget {
  const BottomNavScreen({super.key});

  @override
  State<BottomNavScreen> createState() => _BottomNavScreenState();
}

class _BottomNavScreenState extends State<BottomNavScreen> {
  int _currentIndex = 0;
  bool _badgeCleared = false;

  /// Which tab is on screen, for the tabs themselves: every tab stays alive
  /// in the IndexedStack, and only the visible one should be refreshing.
  final ValueNotifier<int> _visibleTab = ValueNotifier<int>(0);

  late final List<Widget> _screens;

  @override
  void initState() {
    super.initState();
    final tabs = <Widget>[
      const HomePage(),
      // The Shipping tab gets its own ShippingBloc, deliberately separate from
      // the dashboard's. They answer different questions — the dashboard shows
      // today, this tab shows whichever period is selected — and while they
      // shared one bloc each overwrote the other: choosing "This Month" here
      // changed the dashboard's "today" figures, and a dashboard refresh
      // changed this tab's. Shared data comes from the service-level cache
      // (keyed by date window), not from sharing state.
      BlocProvider(
        create: (_) => ShippingBloc(),
        child: const ShippingDashboardPage(),
      ),
      const SupportInboxPage(),
      const NotificationsScreen(),
      const SettingsPage(),
    ];
    _screens = [
      for (var i = 0; i < tabs.length; i++)
        TabSlot(index: i, current: _visibleTab, child: tabs[i]),
    ];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _showTourOnce();
      // A notification tapped while the app was closed waits for this.
      PushNotificationService.instance.setShellReady(true);
    });
  }

  /// The intro tour, the first time this phone reaches the shell. Pushed on
  /// top rather than shown instead, so the dashboard is already loading
  /// underneath and is there the moment the tour is dismissed.
  void _showTourOnce() {
    if (!mounted) return;
    final tour = sl<TourStore>();
    debugPrint('[Tour] seen=${tour.seen}');
    if (tour.seen) return;
    Navigator.of(context).push(IntroTourPage.route(onDone: tour.markSeen));
    debugPrint('[Tour] pushed');
  }

  @override
  void dispose() {
    PushNotificationService.instance.setShellReady(false);
    _visibleTab.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundDark,
      body: IndexedStack(index: _currentIndex, children: _screens),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.cardDark,
          border: Border(
            top: BorderSide(
              color: AppColors.border.withOpacity(0.1),
              width: 0.5,
            ),
          ),
        ),
        child: SafeArea(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _buildNavItem(
                icon: Icons.dashboard_outlined,
                label: 'Dashboard',
                index: 0,
              ),
              _buildNavItem(
                icon: Icons.local_shipping_outlined,
                label: 'Shipping',
                index: 1,
              ),
              _buildNavItem(
                icon: Icons.support_agent_outlined,
                label: 'Support',
                index: 2,
              ),
              _buildNavItem(
                icon: Icons.notifications_none_outlined,
                label: 'Alerts',
                index: 3,
                isNotification: true,
              ),
              _buildNavItem(
                icon: Icons.settings_outlined,
                label: 'Settings',
                index: 4,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem({
    required IconData icon,
    required String label,
    required int index,
    bool isNotification = false,
  }) {
    final bool isSelected = _currentIndex == index;
    final Color color =
        isSelected ? AppColors.primary : AppColors.textSecondary;

    return InkWell(
      onTap: () {
        final previousIndex = _currentIndex;
        setState(() {
          _currentIndex = index;
          if (index == 3) {
            _badgeCleared = true;
          }
        });
        _visibleTab.value = index;

        // Mark all as read ONLY when leaving the Alerts tab
        if (previousIndex == 3 && index != 3) {
          context.read<NotificationsBloc>().add(MarkAllNotificationsAsRead());
          setState(() {
            _badgeCleared =
                false; // Reset badge state for new future notifications
          });
        }
      },
      highlightColor: Colors.transparent,
      splashColor: Colors.transparent,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color:
                      isSelected
                          ? AppColors.primary.withOpacity(0.2)
                          : Colors.transparent,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: color, size: 24),
              ),
              if (isNotification)
                BlocBuilder<NotificationsBloc, NotificationsState>(
                  builder: (context, state) {
                    if (state is NotificationsLoaded &&
                        state.unreadCount > 0 &&
                        !_badgeCleared) {
                      return Positioned(
                        top: 4,
                        right: 4,
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: AppColors.error,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AppColors.cardDark,
                              width: 1.5,
                            ),
                          ),
                        ),
                      );
                    }
                    return const SizedBox.shrink();
                  },
                ),
            ],
          ),
          const SizedBox(height: 4),
          AppReusableText(
            text: label,
            fontSize: 10,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
            color: color,
          ),
        ],
      ),
    );
  }
}
