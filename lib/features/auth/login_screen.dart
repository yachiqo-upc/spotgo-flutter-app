import 'package:spotgo_mobile_app/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/cards.dart';
import '../../core/widgets/page_layout.dart';
import '../../core/widgets/spotgo_logo.dart';
import '../../data/mock/mock_auth_repository.dart';
import '../legal/terms_and_privacy_screen.dart';
import 'password_setup_screen.dart';

/// Sign in for provisioned Parking Admin accounts. There is no public sign-up.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.showDemoHint = true});

  final bool showDemoHint;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscure = true;

  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;
    await AppScope.of(context).auth
        .signIn(_emailController.text, _passwordController.text);
  }

  Future<void> _submitGoogle() async {
    FocusScope.of(context).unfocus();
    await AppScope.of(context).auth.signInWithGoogle();
  }

  Future<void> _openPasswordSetup() async {
    final email = await showPasswordSetup(
      context,
      initialEmail: _emailController.text.trim(),
    );
    if (!mounted || email == null) return;
    _emailController.text = email;
    _passwordController.clear();
  }

  Future<void> _showLanguagePicker() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      final scope = AppScope.of(sheetContext);
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TrText(
                'Language',
                style: Theme.of(sheetContext).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              for (final (code, name) in const [
                ('en-US', 'English'),
                ('es-419', 'Español'),
              ])
                ListTile(
                  selected: scope.language == code,
                  title: Text(name),
                  trailing: scope.language == code
                      ? const Icon(Icons.check)
                      : null,
                  onTap: () {
                    scope.changeLanguage(code);
                    Navigator.pop(sheetContext);
                  },
                ),
            ],
          ),
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final auth = scope.auth;
    final theme = Theme.of(context);

    return Scaffold(
      bottomNavigationBar: MediaQuery.viewInsetsOf(context).bottom > 0
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Center(
                  heightFactor: 1,
                  child: TextButton(
                    key: const Key('terms-login-link'),
                    onPressed: () => showTermsAndPrivacy(context),
                    child: const TrText('Terms and Privacy Policy'),
                  ),
                ),
              ),
            ),
      body: SafeArea(
        child: SingleChildScrollView(
          child: PageContainer(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: ListenableBuilder(
              listenable: auth,
              builder: (context, _) => Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: SpotGoLogo(fontSize: 22),
                          ),
                        ),
                        IconButton(
                          tooltip: context.tr('Change language'),
                          icon: const Icon(Icons.translate),
                          onPressed: _showLanguagePicker,
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    TrText(
                      'Parking Admin',
                      style: theme.textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 6),
                    TrText(
                      'Monitor occupancy, alerts, zones and guest sessions.',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 44),
                    TrText('Sign in', style: theme.textTheme.titleLarge),
                    const SizedBox(height: 10),
                    TrText(
                      'Use the Administrator account enabled by SuperAdmin.',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 18),
                    TextFormField(
                      key: const Key('login-email'),
                      controller: _emailController,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        label: TrText('Email'),
                        hint: TrText('admin@example.com'),
                      ),
                      validator: (value) {
                        final text = value?.trim() ?? '';
                        if (text.isEmpty) return context.tr('Enter your email');
                        if (!_emailPattern.hasMatch(text)) {
                          return context.tr('Enter a valid email');
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      key: const Key('login-password'),
                      controller: _passwordController,
                      obscureText: _obscure,
                      autofillHints: const [AutofillHints.password],
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        label: TrText('Password'),
                        hint: TrText('Enter your password'),
                        suffixIcon: IconButton(
                          tooltip: context.tr(
                            _obscure ? 'Show password' : 'Hide password',
                          ),
                          icon: Icon(
                            _obscure ? Icons.visibility_off : Icons.visibility,
                            color: AppColors.textSecondary,
                          ),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return context.tr('Enter your password');
                        }
                        if (value.length < 8) {
                          return context.tr(
                            'Password must have at least 8 characters',
                          );
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                    if (auth.error != null) ...[
                      Container(
                        key: const Key('login-error'),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.dangerMuted,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: TrText(
                          auth.error!,
                          style: const TextStyle(color: AppColors.danger),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    FilledButton(
                      key: const Key('login-submit'),
                      onPressed: auth.loading ? null : _submit,
                      child: auth.loading
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                              ),
                            )
                          : const TrText('Sign in'),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      key: const Key('login-setup-code'),
                      onPressed: auth.loading ? null : _openPasswordSetup,
                      child: const TrText('Use a setup or password reset code'),
                    ),
                    if (scope.googleEnabled) ...[
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        key: const Key('login-google'),
                        onPressed: auth.loading ? null : _submitGoogle,
                        icon: const Icon(Icons.g_mobiledata, size: 26),
                        label: const TrText('Continue with Google'),
                      ),
                    ],
                    if (widget.showDemoHint) ...[
                      const SizedBox(height: 12),
                      const NoticeCard(
                        title: 'Demo data mode',
                        message:
                            'The SpotGo backend is not connected. Sign in with '
                            '${MockAuthRepository.demoEmail} / '
                            '${MockAuthRepository.demoPassword} to explore '
                            'local sample data.',
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
