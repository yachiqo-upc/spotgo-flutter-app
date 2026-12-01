import 'package:spotgo_mobile_app/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

import '../../app/admin_navigation.dart';
import '../../app/app_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/cards.dart';
import '../../core/widgets/page_layout.dart';
import '../../core/widgets/state_views.dart';
import '../../core/widgets/status_badge.dart';
import '../../data/models/parking_spot.dart';
import '../../data/models/parking_zone.dart';
import '../shell/account_sheet.dart';
import 'zone_form_screen.dart';
import 'zone_infrastructure_screen.dart';

String formatMinutesOfDay(int minutes) =>
    Formatters.time(DateTime(2000, 1, 1, minutes ~/ 60, minutes % 60));

/// Parking zones of the assigned facility (mockup 19, US02).
class ParkingZonesScreen extends StatelessWidget {
  const ParkingZonesScreen({
    super.key,
    this.infrastructureOnly = false,
    this.onPlanSaved,
  });

  final bool infrastructureOnly;
  final VoidCallback? onPlanSaved;

  @override
  Widget build(BuildContext context) {
    final admin = AdminScope.of(context);
    final zones = [...admin.zones]
      ..sort((a, b) {
        final order = (b.updatedAt?.millisecondsSinceEpoch ?? 0).compareTo(
          a.updatedAt?.millisecondsSinceEpoch ?? 0,
        );
        return order == 0 ? a.name.compareTo(b.name) : order;
      });
    if (infrastructureOnly) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ScreenHeader(
            title: 'Parking infrastructure',
            subtitle:
                '${admin.facilityName} · Choose a floor to view or replace its plan',
            onProfileTap: () => showAccountSheet(context),
            onBack: () => Navigator.of(context).maybePop(),
          ),
          if (admin.zones.isEmpty)
            const Card(
              child: EmptyView(
                icon: Icons.layers_outlined,
                title: 'No floors configured',
                message: 'Add a floor in My parking zones.',
              ),
            ),
          for (final zone in zones) ...[
            Card(
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                leading: const CircleAvatar(
                  backgroundColor: AppColors.primaryMuted,
                  foregroundColor: AppColors.primary,
                  child: Icon(Icons.layers_outlined),
                ),
                title: TrText(zone.name),
                subtitle: TrText(
                  '${context.tr('${admin.spotsOfZone(zone.id).length} spots')} · ${context.tr(zone.status.label)}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  final saved = await pushAdminPage<String>(
                    context,
                    ZoneInfrastructureScreen(zoneId: zone.id),
                  );
                  if (context.mounted && saved != null) onPlanSaved?.call();
                },
              ),
            ),
            const SizedBox(height: 8),
          ],
        ],
      );
    }
    final free = admin.countBy(SpotAvailability.available);
    final availableZones = admin.zones.where((z) => z.isActive).length;

    return SingleChildScrollView(
      child: PageContainer(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ScreenHeader(
              title: 'My parking zones',
              subtitle: 'Manage your assigned zones, spots and operating rules',
              onProfileTap: () => showAccountSheet(context),
              onBack: Navigator.of(context).canPop()
                  ? () => Navigator.of(context).maybePop()
                  : null,
            ),
            SectionCard(
              children: [
                InfoRow(
                  title: admin.facilityName,
                  subtitle:
                      '${admin.district} · ${admin.totalSpots} spots · '
                      '$availableZones available zones',
                  trailing: '$free free',
                ),
              ],
            ),
            SectionTitle(
              'Zones',
              trailing: TextButton.icon(
                key: const Key('zone-new'),
                onPressed: () =>
                    pushAdminPage<void>(context, const ZoneFormScreen()),
                icon: const Icon(Icons.add, size: 18),
                label: const TrText('New zone'),
              ),
            ),
            if (admin.zones.isEmpty)
              const Card(
                child: EmptyView(
                  icon: Icons.grid_view,
                  title: 'No zones configured',
                  message: 'Create a zone and assign its parking spots.',
                ),
              )
            else
              for (final zone in zones) ...[
                _ZoneCard(zone: zone),
                const SizedBox(height: 10),
              ],
            const SizedBox(height: 6),
            NoticeCard(
              message:
                  'Your Administrator account is assigned to '
                  '${admin.facilityName}. Reservations follow each zone\'s '
                  'operating hours and changes are recorded in audit history.',
            ),
          ],
        ),
      ),
    );
  }
}

class _ZoneCard extends StatelessWidget {
  const _ZoneCard({required this.zone});

  final ParkingZone zone;

  @override
  Widget build(BuildContext context) {
    final admin = AdminScope.of(context);
    final spots = admin.spotsOfZone(zone.id);
    final free = spots
        .where((s) => s.availability == SpotAvailability.available)
        .length;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: Key('zone-card-${zone.id}'),
        onTap: () =>
            pushAdminPage<void>(context, ZoneFormScreen(zoneId: zone.id)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TrText(
                      zone.name,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  StatusBadge(
                    label: zone.status.label,
                    tone: zone.isActive ? BadgeTone.success : BadgeTone.danger,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              TrText(
                '${zone.district} · ${zone.totalSpots} spots · $free free',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 4),
              TrText(
                '${formatMinutesOfDay(zone.opensAtMinutes)} – '
                '${formatMinutesOfDay(zone.closesAtMinutes)} · '
                '${Formatters.money(zone.ratePerHour * zone.billingFractionMinutes / 60)}'
                ' / ${zone.billingFractionMinutes} min',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: TrText(
                      '${zone.allowedTypes.map((t) => context.tr(t.label)).join(' · ')}\n'
                      '${zone.authorizedProfiles.map((p) => context.tr(p.label)).join(' · ')}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  const TrText(
                    'Edit',
                    style: TextStyle(color: AppColors.primary, fontSize: 14),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
