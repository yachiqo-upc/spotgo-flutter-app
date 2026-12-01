import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/page_layout.dart';
import '../../data/repositories/auth_repository.dart';
import '../../domain/password_policy.dart';
import '../../l10n/app_localizations.dart';

Future<String?> showPasswordSetup(
  BuildContext context, {
  required String initialEmail,
}) => Navigator.of(context).push(
  MaterialPageRoute<String>(
    builder: (_) => _PasswordSetupScreen(initialEmail: initialEmail),
  ),
);

class _PasswordSetupScreen extends StatefulWidget {
  const _PasswordSetupScreen({required this.initialEmail});

  final String initialEmail;

  @override
  State<_PasswordSetupScreen> createState() => _PasswordSetupScreenState();
}

class _PasswordSetupScreenState extends State<_PasswordSetupScreen> {
  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
  static final _codePattern = RegExp(r'^\d{6}$');

  final _formKey = GlobalKey<FormState>();
  final _emailKey = GlobalKey<FormFieldState<String>>();
  late final _email = TextEditingController(text: widget.initialEmail);
  final _code = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  String? _error;
  String? _notice;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<bool> _submit(Future<void> Function() action) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await action();
      return true;
    } on AuthException catch (exception) {
      if (mounted) setState(() => _error = exception.message);
      return false;
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Unable to reach the recovery service. Try again.',
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestCode() async {
    if (_busy || !_emailKey.currentState!.validate()) return;
    final auth = AppScope.of(context).auth;
    final email = _email.text.trim();
    final sent = await _submit(() => auth.requestPasswordReset(email));
    if (!sent || !mounted) return;
    setState(() {
      _notice = 'If an eligible account exists, a new code will be sent.';
    });
  }

  Future<void> _savePassword() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    final auth = AppScope.of(context).auth;
    final email = _email.text.trim();
    final code = _code.text;
    final password = _password.text;
    final saved = await _submit(
      () => auth.confirmPasswordReset(
        email: email,
        code: code,
        newPassword: password,
      ),
    );
    if (!saved || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: TrText('Password updated. Sign in with your new password.'),
      ),
    );
    Navigator.pop(context, email);
  }

  String? _emailError(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return context.tr('Enter your email');
    return _emailPattern.hasMatch(text)
        ? null
        : context.tr('Enter a valid email');
  }

  String? _codeError(String? value) => _codePattern.hasMatch(value ?? '')
      ? null
      : context.tr('Enter the 6-digit code sent to your email');

  String? _passwordError(String? value) {
    final text = value ?? '';
    if (text.isEmpty) return context.tr('Enter your new password');
    final error = PasswordPolicy.errorOf(text);
    return error == null ? null : context.tr(error);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const TrText('Set your password')),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: PageContainer(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: AutofillGroup(
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextFormField(
                          key: _emailKey,
                          controller: _email,
                          enabled: !_busy,
                          keyboardType: TextInputType.emailAddress,
                          autofillHints: const [AutofillHints.email],
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            label: TrText('Email'),
                          ),
                          validator: _emailError,
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          key: const Key('reset-code'),
                          controller: _code,
                          enabled: !_busy,
                          keyboardType: TextInputType.number,
                          autofillHints: const [AutofillHints.oneTimeCode],
                          textInputAction: TextInputAction.next,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          maxLength: 6,
                          decoration: const InputDecoration(
                            label: TrText('Setup or reset code'),
                            counterText: '',
                          ),
                          validator: _codeError,
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          key: const Key('reset-password'),
                          controller: _password,
                          enabled: !_busy,
                          obscureText: _obscure,
                          autofillHints: const [AutofillHints.newPassword],
                          textInputAction: TextInputAction.done,
                          onFieldSubmitted: (_) => _savePassword(),
                          decoration: InputDecoration(
                            label: const TrText('New password'),
                            suffixIcon: IconButton(
                              tooltip: context.tr(
                                _obscure ? 'Show password' : 'Hide password',
                              ),
                              icon: Icon(
                                _obscure
                                    ? Icons.visibility_off
                                    : Icons.visibility,
                              ),
                              onPressed: _busy
                                  ? null
                                  : () => setState(() => _obscure = !_obscure),
                            ),
                          ),
                          validator: _passwordError,
                        ),
                        const SizedBox(height: 12),
                        TrText(
                          'Use uppercase and lowercase letters, a number, and a symbol.',
                          style: theme.textTheme.bodySmall,
                        ),
                        if (_error case final error?) ...[
                          const SizedBox(height: 12),
                          Semantics(
                            liveRegion: true,
                            child: TrText(
                              error,
                              style: const TextStyle(color: AppColors.danger),
                            ),
                          ),
                        ],
                        if (_notice case final notice?) ...[
                          const SizedBox(height: 12),
                          Semantics(liveRegion: true, child: TrText(notice)),
                        ],
                        const SizedBox(height: 20),
                        FilledButton(
                          key: const Key('reset-confirm'),
                          onPressed: _busy ? null : _savePassword,
                          child: const TrText('Save password'),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          key: const Key('reset-resend'),
                          onPressed: _busy ? null : _requestCode,
                          child: const TrText('Request a new code'),
                        ),
                        if (_busy) const LinearProgressIndicator(),
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: _busy
                                ? null
                                : () => Navigator.pop(context),
                            icon: const Icon(Icons.arrow_back),
                            label: const TrText('Back to sign in'),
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
      ),
    );
  }
}
