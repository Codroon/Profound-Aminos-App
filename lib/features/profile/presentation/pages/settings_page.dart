import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../../core/auth/staff_identity.dart';
import '../../../../core/di/injection_container.dart';
import '../../../../core/services/crediential_storage_service.dart';
import '../../../../core/theme/app_colors.dart' show ThemeManager;
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/utils/store_time.dart';
import '../../../../widgets/app_toast.dart';
import '../../../../widgets/confirm_sheet.dart';
import '../../../analytics/bloc/analytics_bloc.dart';
import '../../../analytics/bloc/analytics_state.dart';
import '../../../audit/presentation/pages/activity_page.dart';
import '../../../auth/presentation/pages/admin_login_screen.dart';
import '../../../onboarding/presentation/pages/intro_tour_page.dart';
import '../../../store/presentation/widgets/store_notice_sheet.dart';
import '../../../support/bloc/support_overview_cubit.dart';
import '../../../support/data/reply_identity_store.dart';
import '../../../support/data/richpanel_repository.dart';
import '../../../support/domain/directory.dart';
import '../../../support/presentation/widgets/reply_as_sheet.dart';
import '../widgets/about_sheet.dart';
import '../widgets/brand_header.dart';
import '../widgets/connected_services.dart';
import '../widgets/settings_tiles.dart';
import 'credential_set_up_screen.dart';
import 'richpanel_key_page.dart';
import '../../../support/presentation/pages/macros_page.dart';
import 'notification_settings_page.dart';

/// The Settings tab.
///
/// What's here is what an owner comes to settings for: is everything still
/// connected, who am I replying as, which pushes reach this phone, and a way
/// out. The lifetime figures went back to the dashboard and the cloud backup
/// buttons went away — the app already keeps credentials in Firestore on
/// sign-in, so a manual upload/download pair only invited mistakes.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final ReplyIdentityStore _identity = sl<ReplyIdentityStore>();
  final SupportOverviewCubit _support = sl<SupportOverviewCubit>();

  String? _storeHost;
  bool? _richpanelKeySet;
  List<Agent> _agents = const [];
  bool _agentsLoading = true;
  String _version = '';

  @override
  void initState() {
    super.initState();
    _loadFacts();
  }

  Future<void> _loadFacts() async {
    try {
      final creds = await sl<CredentialStorageService>().getCredentials();
      final host = Uri.tryParse(creds['wooUrl'] ?? '')?.host;
      if (!mounted) return;
      setState(() {
        _storeHost = (host ?? '').isEmpty ? null : host;
        _richpanelKeySet = (creds['richpanelKey'] ?? '').isNotEmpty;
      });
    } catch (_) {}

    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() => _version = '${info.version} (${info.buildNumber})');
    } catch (_) {}

    try {
      final agents = await sl<SupportDirectoryRepository>().getAgents();
      if (!mounted) return;
      setState(() {
        _agents = agents;
        _agentsLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _agentsLoading = false);
    }
  }

  Agent? get _replyAs {
    final id = _identity.agentId;
    if (id == null) return null;
    for (final a in _agents) {
      if (a.id == id) return a;
    }
    return null;
  }

  String get _replyAsSubtitle {
    final agent = _replyAs;
    if (agent != null) return agent.name;
    if (_agentsLoading) return 'Loading agents…';
    if (_agents.isEmpty) return 'Agents unavailable. Check Richpanel';
    return 'Not chosen yet. Pick who replies from this phone';
  }

  void _openCredentials() => _open(const SetupScreen());

  void _openStoreCredentials() =>
      _open(const SetupScreen(section: CredentialSection.store));

  void _openRichpanel() => _open(const RichpanelKeyPage());

  void _open(Widget page) {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => page))
        .then((_) => _loadFacts());
  }

  Future<void> _chooseReplyAs() async {
    if (_agents.isEmpty) {
      AppToast.info(
        context,
        _agentsLoading
            ? 'Still loading the agent list.'
            : 'Couldn\'t load agents from Richpanel.',
      );
      return;
    }
    final agent = await ReplyAsSheet.show(
      context,
      agents: _agents,
      currentId: _identity.agentId,
    );
    if (agent == null) return;
    await _identity.set(agent.id);
    if (mounted) setState(() {});
  }

  Future<void> _logOut() async {
    final confirmed = await ConfirmSheet.show(
      context,
      title: 'Log out?',
      message: 'You\'ll need your email and password to sign in again.',
      confirmLabel: 'Log out',
      destructive: true,
      icon: Icons.logout_rounded,
    );
    if (!confirmed || !mounted) return;

    // Captured before any await: this widget is gone once the login page
    // replaces the shell.
    final navigator = Navigator.of(context, rootNavigator: true);
    try {
      // The store keys stay on the phone; the app decides "signed in" by the
      // Firebase session, so the next launch still lands on sign-in.
      await FirebaseAuth.instance.signOut();
      StoreTime.reset();
      // pushAndRemoveUntil drops every route behind the login page, so back
      // after logout exits the app rather than re-entering it.
      navigator.pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => const AdminLoginPage()),
        (route) => false,
      );
    } catch (e) {
      if (!mounted) return;
      AppToast.error(context, 'Couldn\'t log out. Check the connection.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final email = FirebaseAuth.instance.currentUser?.email;

    return Scaffold(
      backgroundColor: t.background,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 36),
          children: [
            Text(
              'Settings',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
                color: t.textPrimary,
              ),
            ),
            const SizedBox(height: 16),
            BrandHeader(
              name: StaffIdentity.current().name,
              email: email,
              storeHost: _storeHost,
            ),
            const SizedBox(height: 24),
            SettingsGroup(
              title: 'Connected services',
              children: [
                BlocBuilder<AnalyticsBloc, AnalyticsState>(
                  builder: (context, state) {
                    final health = switch (state) {
                      AnalyticsLoaded() => ServiceHealth.connected,
                      AnalyticsError() => ServiceHealth.failing,
                      _ => ServiceHealth.unknown,
                    };
                    return ServiceStatusRow(
                      name: 'WooCommerce',
                      health: health,
                      detail: _storeHost ?? 'Orders, products and revenue',
                      onTap: _openStoreCredentials,
                    );
                  },
                ),
                BlocBuilder<SupportOverviewCubit, SupportOverviewState>(
                  bloc: _support,
                  builder: (context, state) {
                    final health =
                        _richpanelKeySet == false
                            ? ServiceHealth.notSetUp
                            : state.hasData
                            ? ServiceHealth.connected
                            : state.failure != null
                            ? ServiceHealth.failing
                            : ServiceHealth.unknown;
                    return ServiceStatusRow(
                      name: 'Richpanel',
                      health: health,
                      detail: 'Support inbox and replies',
                      onTap: _openRichpanel,
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 22),
            SettingsGroup(
              title: 'Store',
              children: [
                SettingsTile(
                  icon: Icons.campaign_outlined,
                  title: 'Store notice',
                  subtitle: 'A banner across the top of the shop',
                  onTap: () => StoreNoticeSheet.show(context),
                ),
              ],
            ),
            const SizedBox(height: 22),
            SettingsGroup(
              title: 'Team',
              children: [
                SettingsTile(
                  icon: Icons.bolt_outlined,
                  title: 'Macros',
                  subtitle: 'Saved replies for the support reply box',
                  onTap: () => _open(const MacrosPage()),
                ),
                SettingsTile(
                  icon: Icons.history_rounded,
                  title: 'Activity',
                  subtitle: 'Who changed what, and when',
                  onTap:
                      () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const ActivityPage(),
                        ),
                      ),
                ),
              ],
            ),
            const SizedBox(height: 22),
            SettingsGroup(
              title: 'Account',
              children: [
                SettingsTile(
                  icon: Icons.key_rounded,
                  title: 'API credentials',
                  subtitle: 'WooCommerce keys and the Richpanel API key',
                  onTap: _openCredentials,
                ),
                SettingsTile(
                  icon: Icons.notifications_active_outlined,
                  title: 'Notifications',
                  subtitle: 'Which pushes reach this phone',
                  onTap:
                      () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const NotificationSettingsPage(),
                        ),
                      ),
                ),
                SettingsTile(
                  icon: Icons.badge_outlined,
                  title: 'Reply as',
                  subtitle: _replyAsSubtitle,
                  onTap: _chooseReplyAs,
                ),
              ],
            ),
            const SizedBox(height: 22),
            SettingsGroup(
              title: 'App',
              children: [
                ValueListenableBuilder<ThemeMode>(
                  valueListenable: ThemeManager.themeModeNotifier,
                  builder: (context, mode, _) {
                    final dark = mode == ThemeMode.dark;
                    return SettingsSwitchTile(
                      icon:
                          dark
                              ? Icons.dark_mode_outlined
                              : Icons.light_mode_outlined,
                      title: 'Dark mode',
                      subtitle: dark ? 'On' : 'Off',
                      value: dark,
                      onChanged: (_) => ThemeManager.toggleTheme(),
                    );
                  },
                ),
                SettingsTile(
                  icon: Icons.info_outline_rounded,
                  title: 'About',
                  subtitle:
                      _version.isEmpty
                          ? 'Profound Aminos'
                          : 'Profound Aminos · $_version',
                  onTap:
                      () => AboutSheet.show(
                        context,
                        version: _version,
                        onTour:
                            () => Navigator.of(
                              context,
                            ).push(IntroTourPage.route(onDone: () {})),
                      ),
                ),
              ],
            ),
            const SizedBox(height: 30),
            _LogOutButton(onPressed: _logOut),
          ],
        ),
      ),
    );
  }
}

/// Outlined in the error colour: destructive, but not the loudest thing on
/// the page — that's for the confirmation.
class _LogOutButton extends StatelessWidget {
  const _LogOutButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.logout_rounded, size: 20),
      label: const Text('Log out'),
      style: OutlinedButton.styleFrom(
        foregroundColor: t.error,
        side: BorderSide(color: t.error.withValues(alpha: 0.55)),
        padding: const EdgeInsets.symmetric(vertical: 15),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}
