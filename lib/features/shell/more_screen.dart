import 'package:spotgo_mobile_app/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

enum MoreDestination {
  zones,
  guests,
  infrastructure,
  configuration,
  employees,
  audit,
  reports,
}

class MoreScreen extends StatelessWidget {
  const MoreScreen({
    super.key,
    required this.facilityName,
    required this.hasInfrastructure,
  });

  final String facilityName;
  final bool hasInfrastructure;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final options = [
      (MoreDestination.zones, 'My parking zones', 'more-zones'),
      (MoreDestination.guests, 'Guest parking', 'more-guests'),
      if (hasInfrastructure)
        (
          MoreDestination.infrastructure,
          'Parking infrastructure',
          'more-infrastructure',
        ),
      (MoreDestination.audit, 'Audit history', 'more-audit'),
      (MoreDestination.reports, 'Occupancy metrics', 'more-reports'),
      if (hasInfrastructure)
        (MoreDestination.employees, 'Employees', 'more-employees'),
      if (hasInfrastructure)
        (
          MoreDestination.configuration,
          'Parking configuration',
          'more-configuration',
        ),
    ];
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: TrText('More', style: theme.textTheme.headlineSmall),
                ),
                IconButton.filledTonal(
                  tooltip: context.tr('Close'),
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TrText(facilityName, style: theme.textTheme.bodySmall),
            const SizedBox(height: 14),
            for (final (destination, title, key) in options)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: OutlinedButton(
                  key: Key(key),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.textPrimary,
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () => Navigator.pop(context, destination),
                  child: TrText(title),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
