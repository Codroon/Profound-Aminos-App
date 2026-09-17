import 'dart:developer';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:woo_management_app/core/services/crediential_storage_service.dart';
import 'package:woo_management_app/core/services/push_notification_service.dart';
import 'package:woo_management_app/core/theme/app_tokens.dart';
import 'package:woo_management_app/features/home/presentation/pages/bottom_nav_page.dart';
import 'package:woo_management_app/features/profile/presentation/widgets/brand_header.dart';
import 'package:woo_management_app/widgets/app_toast.dart';

/// Sign in with the store's admin account.
///
/// Signing in does two things: authenticates with Firebase, then pulls the
/// store's API credentials from Firestore into secure storage so every
/// service can read them on demand. The phone stays signed in until the
/// person logs out from Settings.
class AdminLoginPage extends StatefulWidget {
  const AdminLoginPage({super.key});

  @override
  State<AdminLoginPage> createState() => _AdminLoginPageState();
}

class _AdminLoginPageState extends State<AdminLoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();
  final _storage = CredentialStorageService();
  bool _busy = false;
  bool _obscure = true;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    log('[AdminLogin] Sign-in started', name: 'AdminLogin');
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: _email.text.trim(),
        password: _password.text,
      );
      log('[AdminLogin] Firebase sign-in succeeded', name: 'AdminLogin');

      final doc =
          await FirebaseFirestore.instance
              .collection('credentials')
              .doc('c4GnCMfHHkJioZ7fcLBQ')
              .get();
      if (!doc.exists) throw const _NoCredentials();
      final data = doc.data()!;
      // Field names only. This used to log the entire document — every store
      // credential in plain text, on every sign-in.
      log(
        '[AdminLogin] Credentials doc fields: ${data.keys.join(', ')}',
        name: 'AdminLogin',
      );
      final creds = {
        'wooKey': (data['wooKey'] ?? '').toString(),
        'wooSecret': (data['wooSecret'] ?? '').toString(),
        'wooUrl': (data['wooUrl'] ?? '').toString(),
        'wpUser': (data['wordPressUserName'] ?? '').toString(),
        'wpPass': (data['wpAppPassword'] ?? '').toString(),
        'wordPressUserName': (data['wordPressUserName'] ?? '').toString(),
        // Richpanel needs only a key: no per-tenant subdomain and no
        // username, so the base URLs live in code as constants.
        'richpanelKey': (data['richpanelKey'] ?? '').toString(),
      };
      // Which credentials are present, never their values.
      log(
        '[AdminLogin] Credentials to store: ${creds.entries.map((e) => '${e.key}=${e.value.isEmpty ? 'empty' : 'set'}').join(', ')}',
        name: 'AdminLogin',
      );
      await _storage.saveCredentials(creds);

      PushNotificationService.instance.syncPreferences().catchError((e) {
        log('[AdminLogin] Push preference sync failed: $e', name: 'AdminLogin');
      });

      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => const BottomNavScreen()),
      );
    } on FirebaseAuthException catch (e) {
      log('[AdminLogin] FirebaseAuthException: ${e.code}', name: 'AdminLogin');
      if (mounted) AppToast.error(context, _describe(e));
    } on _NoCredentials {
      if (mounted) {
        AppToast.error(
          context,
          'Signed in, but the store credentials aren\'t set up in Firebase yet.',
        );
      }
    } catch (e) {
      log('[AdminLogin] Error: $e', name: 'AdminLogin', error: e);
      if (mounted) {
        AppToast.error(context, 'Couldn\'t sign in. Check the connection.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Firebase's messages are written for developers ("The supplied auth
  /// credential is malformed or has expired"); these are for the person
  /// holding the phone.
  static String _describe(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-credential':
      case 'wrong-password':
      case 'user-not-found':
      case 'INVALID_LOGIN_CREDENTIALS':
        return 'Email or password is incorrect.';
      case 'invalid-email':
        return 'That email address doesn\'t look right.';
      case 'user-disabled':
        return 'This account has been disabled.';
      case 'too-many-requests':
        return 'Too many attempts. Wait a few minutes and try again.';
      case 'network-request-failed':
        return 'No connection. Check the network and try again.';
      default:
        return e.message ?? 'Couldn\'t sign in.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Scaffold(
      backgroundColor: t.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 32, 24, 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _formKey,
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Center(child: BrandLockup(width: 210)),
                      const SizedBox(height: 40),
                      Text(
                        'Welcome back',
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.5,
                          color: t.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Sign in to manage the store.',
                        style: TextStyle(fontSize: 15, color: t.textSecondary),
                      ),
                      const SizedBox(height: 28),
                      _Field(
                        label: 'Email',
                        controller: _email,
                        enabled: !_busy,
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.username],
                        textInputAction: TextInputAction.next,
                        onSubmitted: (_) => _passwordFocus.requestFocus(),
                        validator: (v) {
                          final s = (v ?? '').trim();
                          if (s.isEmpty) return 'Enter your email';
                          if (!s.contains('@')) return 'Enter a valid email';
                          return null;
                        },
                      ),
                      const SizedBox(height: 14),
                      _Field(
                        label: 'Password',
                        controller: _password,
                        focusNode: _passwordFocus,
                        enabled: !_busy,
                        obscure: _obscure,
                        autofillHints: const [AutofillHints.password],
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _signIn(),
                        validator:
                            (v) =>
                                (v ?? '').isEmpty
                                    ? 'Enter your password'
                                    : null,
                        suffix: IconButton(
                          tooltip: _obscure ? 'Show password' : 'Hide password',
                          icon: Icon(
                            _obscure
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            size: 21,
                            color: t.textSecondary,
                          ),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                      const SizedBox(height: 26),
                      FilledButton(
                        onPressed: _busy ? null : _signIn,
                        style: FilledButton.styleFrom(
                          backgroundColor: t.primary,
                          disabledBackgroundColor: t.primary.withValues(
                            alpha: 0.7,
                          ),
                          foregroundColor: Colors.white,
                          disabledForegroundColor: Colors.white,
                          minimumSize: const Size.fromHeight(54),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 180),
                          child:
                              _busy
                                  ? const SizedBox(
                                    key: ValueKey('busy'),
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.4,
                                      color: Colors.white,
                                    ),
                                  )
                                  : const Text(
                                    'Sign in',
                                    key: ValueKey('label'),
                                  ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'Use the store admin account. Ask the owner if you '
                        'don\'t have one.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.4,
                          color: t.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NoCredentials implements Exception {
  const _NoCredentials();
}

/// A labelled text field on the app's surface, with the label above rather
/// than floating inside — the floating label was clipping in the old fields.
class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.controller,
    required this.validator,
    this.focusNode,
    this.enabled = true,
    this.obscure = false,
    this.keyboardType,
    this.autofillHints,
    this.textInputAction,
    this.onSubmitted,
    this.suffix,
  });

  final String label;
  final TextEditingController controller;
  final FormFieldValidator<String> validator;
  final FocusNode? focusNode;
  final bool enabled;
  final bool obscure;
  final TextInputType? keyboardType;
  final Iterable<String>? autofillHints;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final Widget? suffix;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: color, width: width),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: t.textSecondary,
          ),
        ),
        const SizedBox(height: 7),
        TextFormField(
          controller: controller,
          focusNode: focusNode,
          enabled: enabled,
          obscureText: obscure,
          keyboardType: keyboardType,
          autofillHints: autofillHints,
          textInputAction: textInputAction,
          onFieldSubmitted: onSubmitted,
          validator: validator,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          autocorrect: false,
          enableSuggestions: !obscure,
          style: TextStyle(fontSize: 15.5, color: t.textPrimary),
          cursorColor: t.primary,
          decoration: InputDecoration(
            filled: true,
            fillColor: t.surface,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 15,
            ),
            suffixIcon: suffix,
            border: border(t.border),
            enabledBorder: border(t.border),
            disabledBorder: border(t.border.withValues(alpha: 0.6)),
            focusedBorder: border(t.primary, 1.6),
            errorBorder: border(t.error),
            focusedErrorBorder: border(t.error, 1.6),
            errorStyle: TextStyle(color: t.error, fontSize: 12),
          ),
        ),
      ],
    );
  }
}
