import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/password_policy.dart';
import '../../core/widgets/cards.dart';
import '../../data/models/admin_account.dart';
import '../../data/models/admin_profile.dart';
import '../../data/models/admin_session.dart';
import '../../data/remote/remote_parking_repository.dart';
import '../../l10n/app_localizations.dart';
import '../../data/repositories/auth_repository.dart';
import '../../state/auth_controller.dart';

Future<void> showAccountSheet(BuildContext context) {
  final auth = AppScope.of(context).auth;
  final account = auth.account;
  if (account == null) return Future.value();
  final isRemote =
      AppScope.of(context).parkingRepository is RemoteParkingRepository;

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    builder: (sheetContext) => ListenableBuilder(
      listenable: auth,
      builder: (sheetContext, _) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: ListView(
            shrinkWrap: true,
            children: [
              Row(
                children: [
                  const CircleAvatar(
                    radius: 24,
                    backgroundColor: AppColors.primaryMuted,
                    child: Icon(Icons.person, color: AppColors.primary),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          account.fullName,
                          style: Theme.of(sheetContext).textTheme.titleMedium,
                        ),
                        Text(
                          account.email,
                          style: Theme.of(sheetContext).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SectionCard(
                children: [
                  const InfoRow(title: 'Role', trailing: 'Parking Admin'),
                  InfoRow(
                    title: 'Assigned facility',
                    subtitle: '${account.facilityName} · ${account.district}',
                  ),
                ],
              ),
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                key: const Key('sign-out'),
                icon: const Icon(Icons.logout),
                label: const TrText('Sign out'),
                onPressed: () async {
                  Navigator.of(sheetContext).popUntil((route) => route.isFirst);
                  await auth.signOut();
                },
              ),
              const SizedBox(height: 12),
              Builder(
                builder: (context) {
                  final scope = AppScope.of(context);
                  return SectionCard(
                    children: [
                      const InfoRow(title: 'Language'),
                      for (final (code, label) in const [
                        ('en-US', 'English'),
                        ('es-419', 'Español'),
                      ])
                        ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                          ),
                          selected: scope.language == code,
                          selectedColor: AppColors.primary,
                          title: Text(label),
                          trailing: Icon(
                            scope.language == code
                                ? Icons.radio_button_checked
                                : Icons.radio_button_unchecked,
                            size: 20,
                          ),
                          onTap: () => scope.changeLanguage(code),
                        ),
                    ],
                  );
                },
              ),
              if (!isRemote) ...[
                const SizedBox(height: 12),
                const NoticeCard(
                  message:
                      'Account enabled by SuperAdmin. Operational data shown in '
                      'this build is local sample data.',
                ),
              ],
              if (auth.warning != null) ...[
                const SizedBox(height: 12),
                NoticeCard(message: auth.warning!),
              ],
              if (auth.retrySeconds > 0) ...[
                const SizedBox(height: 8),
                Text('Try again in ${auth.retrySeconds}s'),
              ],
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const Key('edit-profile'),
                onPressed: () => _editProfile(sheetContext, auth, account),
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Edit profile'),
              ),
              OutlinedButton.icon(
                key: const Key('change-password'),
                onPressed: () => _changePassword(sheetContext, auth),
                icon: const Icon(Icons.lock_outline),
                label: const Text('Change password'),
              ),
              OutlinedButton.icon(
                key: const Key('manage-sessions'),
                onPressed: () => _showSessions(sheetContext, auth),
                icon: const Icon(Icons.devices_outlined),
                label: const Text('Sessions'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<void> _editProfile(
  BuildContext context,
  AuthController auth,
  AdminAccount account,
) async {
  try {
    final profile = await auth.profile();
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) =>
          _ProfileDialog(auth: auth, profile: profile, email: account.email),
    );
  } on AuthException catch (error) {
    if (context.mounted) _showError(context, error.message);
  }
}

class _ProfileDialog extends StatefulWidget {
  const _ProfileDialog({
    required this.auth,
    required this.profile,
    required this.email,
  });

  final AuthController auth;
  final AdminProfile profile;
  final String email;

  @override
  State<_ProfileDialog> createState() => _ProfileDialogState();
}

class _ProfileDialogState extends State<_ProfileDialog> {
  late final _firstName = TextEditingController(text: widget.profile.firstName);
  late final _lastName = TextEditingController(text: widget.profile.lastName);
  late final _phone = TextEditingController(text: widget.profile.phone);
  late final _email = TextEditingController(text: widget.email);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _firstName.dispose();
    _lastName.dispose();
    _phone.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if ([
      _firstName,
      _lastName,
      _phone,
      _email,
    ].any((controller) => controller.text.trim().isEmpty)) {
      setState(() => _error = 'All profile fields are required.');
      return;
    }
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(_email.text.trim())) {
      setState(() => _error = 'Enter a valid email address.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.auth.updateProfile(
        firstName: _firstName.text,
        lastName: _lastName.text,
        phone: _phone.text,
        email: _email.text,
      );
      if (mounted) Navigator.pop(context);
    } on AuthException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.auth,
    builder: (context, _) => AlertDialog(
      title: const Text('Edit profile'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('profile-first-name'),
              controller: _firstName,
              decoration: const InputDecoration(labelText: 'First name'),
            ),
            TextField(
              key: const Key('profile-last-name'),
              controller: _lastName,
              decoration: const InputDecoration(labelText: 'Last name'),
            ),
            TextField(
              key: const Key('profile-phone'),
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Phone'),
            ),
            TextField(
              key: const Key('profile-email'),
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Email'),
            ),
            if (widget.auth.retrySeconds > 0)
              Text('Try again in ${widget.auth.retrySeconds}s'),
            if (_error != null) Text(_error!),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving || widget.auth.retrySeconds > 0 ? null : _save,
          child: _saving
              ? const CircularProgressIndicator()
              : const Text('Save'),
        ),
      ],
    ),
  );
}

Future<void> _changePassword(BuildContext context, AuthController auth) async {
  final currentPassword = TextEditingController();
  final newPassword = TextEditingController();
  final confirmPassword = TextEditingController();
  String? error;
  var saving = false;
  final changed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setState) => ListenableBuilder(
        listenable: auth,
        builder: (context, _) => AlertDialog(
          title: const Text('Change password'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: currentPassword,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Current password',
                ),
              ),
              TextField(
                controller: newPassword,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'New password'),
              ),
              TextField(
                controller: confirmPassword,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Confirm new password',
                ),
              ),
              if (auth.retrySeconds > 0)
                Text('Try again in ${auth.retrySeconds}s'),
              if (error != null) Text(error!),
            ],
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: saving || auth.retrySeconds > 0
                  ? null
                  : () async {
                      if (newPassword.text != confirmPassword.text) {
                        setState(() => error = 'Passwords do not match.');
                        return;
                      }
                      final policyError = passwordPolicyError(newPassword.text);
                      if (policyError != null) {
                        setState(() => error = policyError);
                        return;
                      }
                      setState(() {
                        saving = true;
                        error = null;
                      });
                      try {
                        await auth.changePassword(
                          currentPassword: currentPassword.text,
                          newPassword: newPassword.text,
                        );
                        if (context.mounted) Navigator.pop(context, true);
                      } on AuthException catch (exception) {
                        if (context.mounted) {
                          setState(() => error = exception.message);
                        }
                      } finally {
                        if (context.mounted) setState(() => saving = false);
                      }
                    },
              child: saving
                  ? const CircularProgressIndicator()
                  : const Text('Change'),
            ),
          ],
        ),
      ),
    ),
  );
  currentPassword.dispose();
  newPassword.dispose();
  confirmPassword.dispose();
  if (changed == true && context.mounted) {
    Navigator.of(context).popUntil((route) => route.isFirst);
  }
}

Future<void> _showSessions(BuildContext context, AuthController auth) async {
  try {
    final sessions = await auth.sessions();
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) =>
          _SessionsDialog(auth: auth, sessions: sessions),
    );
  } on AuthException catch (error) {
    if (context.mounted) _showError(context, error.message);
  }
}

class _SessionsDialog extends StatefulWidget {
  const _SessionsDialog({required this.auth, required this.sessions});
  final AuthController auth;
  final List<AdminSession> sessions;

  @override
  State<_SessionsDialog> createState() => _SessionsDialogState();
}

class _SessionsDialogState extends State<_SessionsDialog> {
  String? _error;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.auth,
    builder: (context, _) => AlertDialog(
      title: const Text('Active sessions'),
      content: SizedBox(
        width: 440,
        child: widget.sessions.isEmpty
            ? Text(
                widget.auth.retrySeconds > 0
                    ? 'Try again in ${widget.auth.retrySeconds}s'
                    : 'No usable sessions.',
              )
            : ListView(
                shrinkWrap: true,
                children: [
                  for (final session in widget.sessions)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(session.status),
                      subtitle: Text(
                        session.lastActivityAt?.toLocal().toString() ??
                            session.createdAt?.toLocal().toString() ??
                            'Activity unavailable',
                      ),
                      trailing: IconButton(
                        tooltip: 'Revoke session',
                        icon: const Icon(Icons.logout),
                        onPressed: () async {
                          final navigator = Navigator.of(context);
                          try {
                            await widget.auth.revokeSession(session.id);
                            if (mounted) navigator.pop();
                          } on AuthException catch (error) {
                            if (mounted) setState(() => _error = error.message);
                          }
                        },
                      ),
                    ),
                ],
              ),
      ),
      actions: [
        if (_error != null) Expanded(child: Text(_error!)),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

void _showError(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}
