import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/admin_navigation.dart';
import '../../app/app_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/cards.dart';
import '../../l10n/app_localizations.dart';
import '../legal/terms_and_conditions_screen.dart';
import '../zones/parking_configuration_screen.dart';

Future<void> showAccountSheet(BuildContext context) {
  final auth = AppScope.of(context).auth;
  final account = auth.account;
  final live = context
      .getInheritedWidgetOfExactType<AdminScope>()
      ?.notifier
      ?.liveParking;
  final email = live == null
      ? account?.facilityEmail
      : live.parkingContact['email'] as String?;
  final phone = live == null
      ? account?.facilityPhone
      : live.parkingContact['phone'] as String?;
  final website = live == null
      ? account?.facilityWebsite
      : live.parkingContact['website'] as String?;

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (account == null) ...[
              TrText(
                'Account',
                style: Theme.of(sheetContext).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              const TrText('Sign in to get started.'),
            ] else ...[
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
                        if (account.fullName != account.email)
                          Text(
                            account.email,
                            style: Theme.of(sheetContext).textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              SectionCard(
                children: [
                  const InfoRow(title: 'Role', trailing: 'Parking Admin'),
                  InfoRow(
                    title: 'Assigned facility',
                    subtitle: '${account.facilityName} · ${account.district}',
                  ),
                ],
              ),
              const SizedBox(height: 18),
              SectionCard(
                children: [
                  InfoRow(
                    title: 'Parking contact details',
                    trailingWidget: live == null
                        ? null
                        : IconButton(
                            tooltip: sheetContext.tr(
                              'Edit parking contact details',
                            ),
                            icon: const Icon(Icons.edit_outlined),
                            color: AppColors.primary,
                            onPressed: () {
                              Navigator.of(sheetContext).pop();
                              unawaited(
                                pushAdminPage<void>(
                                  context,
                                  const ParkingConfigurationScreen(),
                                ),
                              );
                            },
                          ),
                  ),
                  if (email != null) InfoRow(title: 'Email', subtitle: email),
                  if (phone != null)
                    InfoRow(title: 'Contact phone', subtitle: phone),
                  if (website != null)
                    InfoRow(title: 'Parking website', subtitle: website),
                  if (email == null && phone == null && website == null)
                    const InfoRow(title: 'No parking contact details yet'),
                ],
              ),
            ],
            const SizedBox(height: 20),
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
            if (account != null) ...[
              const SizedBox(height: 12),
              ListTile(
                key: const Key('terms-profile-link'),
                leading: const Icon(Icons.description_outlined),
                title: const TrText('Terms and Conditions'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(showTermsAndConditions(context));
                },
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                key: const Key('sign-out'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.danger,
                  side: const BorderSide(color: AppColors.danger),
                ),
                icon: const Icon(Icons.logout),
                label: const TrText('Sign out'),
                onPressed: () {
                  Navigator.of(sheetContext).popUntil((route) => route.isFirst);
                  auth.signOut();
                },
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
