import 'package:spotgo_mobile_app/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../data/repositories/auth_repository.dart';
import '../../domain/password_policy.dart';

/// Two step password recovery.
///
/// Step one asks for the account email and calls
/// `POST /authentication/password-reset/request`, which asks the backend to
/// deliver a one-time code through its configured email provider (Resend).
/// Step two validates that code with `POST /authentication/password-reset/confirm`.
Future<void> showPasswordResetDialog(BuildContext context) =>
    showDialog<void>(
      context: context,
      builder: (_) => const PasswordResetDialog(),
    );

enum _ResetStep { request, confirm }

class PasswordResetDialog extends StatefulWidget {
  const PasswordResetDialog({super.key});

  @override
  State<PasswordResetDialog> createState() => _PasswordResetDialogState();
}

class _PasswordResetDialogState extends State<PasswordResetDialog> {
  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
  static final _codePattern = RegExp(r'^\d{6}$');

  final _requestCodeKey = GlobalKey<FormState>();
  final _confirmCodeKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _codeController = TextEditingController();
  final _passwordController = TextEditingController();
  final _repeatController = TextEditingController();

  _ResetStep _step = _ResetStep.request;
  bool _busy = false;
  bool _obscure = true;
  String? _error;
  String? _notice;

  @override
  void dispose() {
    _emailController.dispose();
    _codeController.dispose();
    _passwordController.dispose();
    _repeatController.dispose();
    super.dispose();
  }

  /// Runs [action] with the shared loading and error state of the dialog.
  Future<bool> _guard(Future<void> Function() action) async {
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
          () =>
              _error = 'Unable to reach the recovery service. Try again.',
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestCode() async {
    if (!_requestCodeKey.currentState!.validate()) return;
    final auth = AppScope.of(context).auth;
    FocusScope.of(context).unfocus();
    final sent = await _guard(
      () => auth.requestPasswordReset(_emailController.text),
    );
    if (!sent || !mounted) return;
    setState(() {
      _step = _ResetStep.confirm;
      _notice =
          'If the email belongs to a Parking Admin account, a one-time code '
          'is on its way.';
    });
  }

  Future<void> _resendCode() async {
    final auth = AppScope.of(context).auth;
    FocusScope.of(context).unfocus();
    final sent = await _guard(
      () => auth.requestPasswordReset(_emailController.text),
    );
    if (!sent || !mounted) return;
    setState(() => _notice = 'A new code was sent.');
  }

  Future<void> _confirmCode() async {
    if (!_confirmCodeKey.currentState!.validate()) return;
    final auth = AppScope.of(context).auth;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    FocusScope.of(context).unfocus();
    final applied = await _guard(
      () => auth.confirmPasswordReset(
        email: _emailController.text,
        code: _codeController.text.trim(),
        newPassword: _passwordController.text,
      ),
    );
    if (!applied || !mounted) return;
    navigator.pop();
    messenger.showSnackBar(
      SnackBar(
        content: TrText('Password updated. Sign in with your new password.'),
      ),
    );
  }

  String? _emailError(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return context.tr('Enter your email');
    if (!_emailPattern.hasMatch(text)) {
      return context.tr('Enter a valid email');
    }
    return null;
  }

  String? _codeError(String? value) {
    if (!_codePattern.hasMatch((value ?? '').trim())) {
      return context.tr('Enter the 6-digit code sent to your email');
    }
    return null;
  }

  String? _passwordError(String? value) {
    final text = value ?? '';
    if (text.isEmpty) return context.tr('Enter your new password');
    final policyError = PasswordPolicy.errorOf(text);
    return policyError == null ? null : context.tr(policyError);
  }

  String? _repeatError(String? value) {
    if (value != _passwordController.text) {
      return context.tr('The passwords do not match.');
    }
    return null;
  }

  Widget _message(String text, Color color) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.surfaceAlt,
      borderRadius: BorderRadius.circular(12),
    ),
    child: TrText(text, style: TextStyle(color: color)),
  );

  InputDecoration _field(
    String label, {
    bool passwordField = false,
    String? counterText,
  }) => InputDecoration(
        label: TrText(label),
        enabled: !_busy,
        counterText: counterText,
        suffixIcon: passwordField
            ? IconButton(
                tooltip: context.tr(
                  _obscure ? 'Show password' : 'Hide password',
                ),
                icon: Icon(
                  _obscure ? Icons.visibility_off : Icons.visibility,
                  color: AppColors.textSecondary,
                ),
                onPressed: () => setState(() => _obscure = !_obscure),
              )
            : null,
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      scrollable: true,
      title: TrText(
        'Reset your password',
        style: theme.textTheme.titleLarge,
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_step == _ResetStep.request) ...[
              TrText(
                'Enter the email of your Parking Admin account. SpotGo sends '
                'a one-time code that expires in 15 minutes.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              Form(
                key: _requestCodeKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      key: const Key('reset-email'),
                      controller: _emailController,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      textInputAction: TextInputAction.done,
                      enabled: !_busy,
                      decoration: _field('Email'),
                      validator: _emailError,
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      key: const Key('reset-send'),
                      onPressed: _busy ? null : _requestCode,
                      child: _busy
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                              ),
                            )
                          : const TrText('Send code'),
                    ),
                  ],
                ),
              ),
            ] else ...[
              Form(
                key: _confirmCodeKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      key: const Key('reset-code'),
                      controller: _codeController,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.next,
                      maxLength: 6,
                      enabled: !_busy,
                      decoration: _field('One-time code', counterText: ''),
                      validator: _codeError,
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      key: const Key('reset-password'),
                      controller: _passwordController,
                      obscureText: _obscure,
                      autofillHints: const [AutofillHints.newPassword],
                      textInputAction: TextInputAction.next,
                      enabled: !_busy,
                      decoration: _field('New password', passwordField: true),
                      validator: _passwordError,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const Key('reset-password-repeat'),
                      controller: _repeatController,
                      obscureText: _obscure,
                      autofillHints: const [AutofillHints.newPassword],
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _confirmCode(),
                      enabled: !_busy,
                      decoration: _field(
                        'Confirm new password',
                        passwordField: true,
                      ),
                      validator: _repeatError,
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      key: const Key('reset-confirm'),
                      onPressed: _busy ? null : _confirmCode,
                      child: _busy
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                              ),
                            )
                          : const TrText('Update password'),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      key: const Key('reset-resend'),
                      onPressed: _busy ? null : _resendCode,
                      child: const TrText('Send a new code'),
                    ),
                  ],
                ),
              ),
            ],
            if (_notice != null) ...[
              const SizedBox(height: 14),
              _message(_notice!, AppColors.success),
            ],
            if (_error != null) ...[
              const SizedBox(height: 14),
              _message(_error!, AppColors.danger),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('reset-cancel'),
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const TrText('Cancel'),
        ),
      ],
    );
  }
}
