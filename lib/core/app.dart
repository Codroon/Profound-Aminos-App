import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:woo_management_app/core/routes/app_routes.dart';
import 'package:woo_management_app/features/analytics/bloc/analytics_bloc.dart';
import 'package:woo_management_app/features/gorgias/bloc/gorgias_bloc.dart';
import 'package:woo_management_app/features/products/bloc/product_bloc.dart';
import 'package:woo_management_app/features/notifications/bloc/notifications_bloc.dart';
import '../features/home/presentation/pages/bottom_nav_page.dart';
import '../features/auth/presentation/pages/admin_login_screen.dart';
import 'theme/app_theme.dart';
import 'theme/app_colors.dart';
import 'di/injection_container.dart' as di;
import 'services/credential_initialization_service.dart';
import '../features/shipping/bloc/shipping_bloc.dart';

class App extends StatefulWidget {
  const App({super.key});

  @override
  State<App> createState() => _AppState();
}

class _AppState extends State<App> {
  bool _isLoading = true;
  bool _showHome = false;

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: true),
  );

  @override
  void initState() {
    super.initState();
    _tryRestoreSession();
  }

  Future<void> _tryRestoreSession() async {
    try {
      final wooKey = await _storage
          .read(key: 'wooKey')
          .timeout(const Duration(seconds: 3));

      if (wooKey == null || wooKey.isEmpty) {
        debugPrint('[App] No credentials found — showing login.');
        if (mounted) setState(() => _isLoading = false);
        return;
      }

      await CredentialInitializationService().initializeCredentials().timeout(
        const Duration(seconds: 5),
      );

      debugPrint('[App] Credentials restored — navigating to home.');
      if (mounted) {
        setState(() {
          _isLoading = false;
          _showHome = true;
        });
      }
    } catch (e) {
      debugPrint('[App] Session restore failed: $e');
      try {
        await _storage.deleteAll().timeout(const Duration(seconds: 2));
      } catch (_) {}
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: ThemeManager.themeModeNotifier.value,
        home: const _SplashScreen(),
      );
    }

    return MultiBlocProvider(
      providers: [
        BlocProvider(create: (_) => di.sl<AnalyticsBloc>()),
        BlocProvider(create: (_) => di.sl<GorgiasBloc>()),
        BlocProvider(create: (_) => di.sl<ProductBloc>()),
        // These two are get_it singletons, so they are provided by value:
        // BlocProvider(create:) takes ownership and closes the bloc on dispose,
        // while get_it would carry on handing out the now-closed instance to
        // anything resolving it later (the push-notification service does
        // exactly that for NotificationsBloc).
        BlocProvider.value(value: di.sl<ShippingBloc>()),
        BlocProvider.value(
          value: di.sl<NotificationsBloc>()..add(LoadNotifications()),
        ),
      ],
      child: ValueListenableBuilder<ThemeMode>(
        valueListenable: ThemeManager.themeModeNotifier,
        builder: (context, themeMode, _) {
          return MaterialApp(
            // These two lines work together — keep both.
            //
            // Most screens read colours from AppColors, a global that nothing
            // tells to rebuild when the theme changes. Keying MaterialApp by the
            // mode swaps in a fresh MaterialApp on every toggle, which rebuilds
            // everything below it in the new colours.
            //
            // It does NOT lose navigation or screen state, because the
            // navigator carries a GlobalKey: Flutter moves the existing
            // Navigator — routes, tab index, scroll positions, form input —
            // into the new MaterialApp instead of recreating it. Remove or
            // localise navigatorKey and theme toggling starts dumping the user
            // back to the dashboard. Remove the ValueKey and screens stop
            // repainting on a toggle.
            //
            // Widgets using context.tokens don't depend on this; it exists for
            // the AppColors screens and can go once they have migrated.
            navigatorKey: AppRouter.navigatorKey,
            key: ValueKey(themeMode),
            title: 'Profound Aminon',
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: themeMode,
            onGenerateRoute: AppRouter.generateRoute,
            debugShowCheckedModeBanner: false,
            home: _showHome ? const BottomNavScreen() : const AdminLoginPage(),
          );
        },
      ),
    );
  }
}

class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Center(
        child: CircularProgressIndicator(
          color: AppColors.primary,
        ),
      ),
    );
  }
}
