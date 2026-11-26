import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_scope.dart';
import '../../core/utils/password_policy.dart';
import '../../data/repositories/auth_repository.dart';

class PasswordResetScreen extends StatefulWidget {
  const PasswordResetScreen({super.key, this.initialEmail = ''});

  final String initialEmail;

  @override
  State<PasswordResetScreen> createState() => _PasswordResetScreenState();
}

class _PasswordResetScreenState extends State<PasswordResetScreen> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _requested = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _email.text = widget.initialEmail;
  }

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _requestCode() async {
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(_email.text.trim())) {
      setState(() => _error = 'Enter a valid email address.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AppScope.of(context).auth.requestPasswordReset(_email.text.trim());
      if (mounted) setState(() => _requested = true);
    } on AuthException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmReset() async {
    if (_code.text.length != 6) {
      setState(() => _error = 'Enter the 6-digit code.');
      return;
    }
    if (_password.text != _confirm.text) {
      setState(() => _error = 'Passwords do not match.');
      return;
    }
    final policyError = passwordPolicyError(_password.text);
    if (policyError != null) {
      setState(() => _error = policyError);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AppScope.of(context).auth.confirmPasswordReset(
        email: _email.text.trim(),
        code: _code.text,
        newPassword: _password.text,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Password updated. Sign in again.')),
      );
      Navigator.of(context).pop();
    } on AuthException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = AppScope.of(context).auth;
    return Scaffold(
      appBar: AppBar(title: const Text('Forgot password? / Primer ingreso')),
      body: ListenableBuilder(
        listenable: auth,
        builder: (context, _) => SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                _requested
                    ? 'Enter your email code'
                    : 'Request a password code',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('reset-email'),
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                enabled: !_requested && !_busy,
                decoration: const InputDecoration(labelText: 'Email'),
              ),
              if (_requested) ...[
                const SizedBox(height: 12),
                TextField(
                  key: const Key('reset-code'),
                  controller: _code,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6),
                  ],
                  decoration: const InputDecoration(labelText: '6-digit code'),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('reset-new-password'),
                  controller: _password,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'New password'),
                ),
                const SizedBox(height: 6),
                const Text(
                  'At least 8 characters, uppercase, lowercase, number and symbol.',
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('reset-confirm-password'),
                  controller: _confirm,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Confirm new password',
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              if (auth.retrySeconds > 0) ...[
                const SizedBox(height: 8),
                Text('Try again in ${auth.retrySeconds}s'),
              ],
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _busy || auth.retrySeconds > 0
                    ? null
                    : _requested
                    ? _confirmReset
                    : _requestCode,
                child: _busy
                    ? const CircularProgressIndicator()
                    : Text(_requested ? 'Confirm new password' : 'Send code'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
