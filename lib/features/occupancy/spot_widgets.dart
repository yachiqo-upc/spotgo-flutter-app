import 'package:spotgo_mobile_app/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/cards.dart';
import '../../core/widgets/status_badge.dart';
import '../../data/models/parking_spot.dart';
import '../../data/remote/remote_parking_repository.dart';

BadgeTone availabilityTone(ParkingSpot spot) {
  if (spot.hasUnvalidatedOccupancy) return BadgeTone.danger;
  return switch (spot.availability) {
    SpotAvailability.available => BadgeTone.success,
    SpotAvailability.reserved => BadgeTone.reserved,
    SpotAvailability.employeeReserved => BadgeTone.employee,
    SpotAvailability.maintenance => BadgeTone.warning,
    SpotAvailability.occupied => BadgeTone.info,
    SpotAvailability.unavailable => BadgeTone.danger,
    SpotAvailability.inactive => BadgeTone.neutral,
  };
}

Color _spotColor(SpotAvailability availability) => switch (availability) {
  SpotAvailability.available => AppColors.success,
  SpotAvailability.occupied => const Color(0xFF456187),
  SpotAvailability.reserved => AppColors.spotReserved,
  SpotAvailability.employeeReserved => BadgeTone.employee.foreground,
  SpotAvailability.maintenance => AppColors.warning,
  SpotAvailability.unavailable => AppColors.danger,
  SpotAvailability.inactive => const Color(0xFFAAA3AD),
};

class SpotLegend extends StatelessWidget {
  const SpotLegend({super.key});

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TrText(
                  'Spot status',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              IconButton(
                tooltip: context.tr('What do the spot colors mean?'),
                icon: const Icon(
                  Icons.info_outline,
                  size: 18,
                  color: AppColors.primary,
                ),
                onPressed: () => _showGuide(context),
              ),
            ],
          ),
          LayoutBuilder(
            builder: (context, constraints) => Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                for (final status in SpotAvailability.values)
                  SizedBox(
                    width: (constraints.maxWidth - 12) / 2,
                    child: _SpotLegendLabel(status: status),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Future<void> _showGuide(BuildContext context) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: AppColors.border),
      ),
      title: const TrText('Spot status'),
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final status in SpotAvailability.values)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppColors.surfaceAlt,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _SpotLegendLabel(status: status),
                        const SizedBox(height: 4),
                        TrText(switch (status) {
                          SpotAvailability.available =>
                            'Free now and ready to use.',
                          SpotAvailability.reserved =>
                            'Held for a reservation.',
                          SpotAvailability.employeeReserved => 'Held for an employee during the assigned schedule.',
                          SpotAvailability.maintenance => 'Blocked while an assigned worker completes maintenance.',
                          SpotAvailability.occupied =>
                            'A vehicle is present or a session is open.',
                          SpotAvailability.inactive => 'Waiting to be enabled, for example after an adjustment payment.',
                          SpotAvailability.unavailable => 'Out of service or missing a reliable sensor reading.',
                        }, style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const TrText('Close'),
        ),
      ],
    ),
  );
}

class _SpotLegendLabel extends StatelessWidget {
  const _SpotLegendLabel({required this.status});

  final SpotAvailability status;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(
          color: _spotColor(status),
          shape: BoxShape.circle,
        ),
      ),
      const SizedBox(width: 6),
      Flexible(
        child: TrText(
          status.label,
          style: Theme.of(context).textTheme.labelMedium,
        ),
      ),
    ],
  );
}

/// Zone block of the map: spot tiles split by a driving lane like mockup 16.
class ZoneSpotsCard extends StatelessWidget {
  const ZoneSpotsCard({
    super.key,
    required this.title,
    required this.totalSpots,
    required this.spots,
    required this.onSpotTap,
    this.showLane = true,
    this.plan,
    this.allowInlineZoom = true,
    this.loadingPlan = false,
    this.onExpand,
  });

  final String title;
  final int totalSpots;
  final List<ParkingSpot> spots;
  final ValueChanged<ParkingSpot> onSpotTap;
  final bool showLane;
  final FloorPlanPreview? plan;
  final bool allowInlineZoom;
  final bool loadingPlan;
  final VoidCallback? onExpand;

  @override
  Widget build(BuildContext context) {
    final floorPlan = plan;
    final showPlan =
        floorPlan != null && floorPlan.spots.any((spot) => spot.spotId != null);
    final splitLane = showLane && spots.length > 4;
    final half = (spots.length / 2).ceil();
    final top = splitLane ? spots.sublist(0, half) : spots;
    final bottom = splitLane ? spots.sublist(half) : const <ParkingSpot>[];

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: TrText(
                    title.toUpperCase(),
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TrText(
                  '$totalSpots spots',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (onExpand != null)
                  IconButton(
                    tooltip: context.tr('Open floor occupancy details'),
                    icon: const Icon(Icons.open_in_full, size: 18),
                    onPressed: onExpand,
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (loadingPlan)
              const AspectRatio(
                aspectRatio: 1.5,
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else if (showPlan)
              _OccupancyFloorPlan(
                plan: floorPlan,
                spots: spots,
                onSpotTap: onSpotTap,
                allowZoom: allowInlineZoom,
              )
            else
              _SpotGrid(spots: top, onSpotTap: onSpotTap),
            if (!loadingPlan && !showPlan && splitLane) ...[
              const SizedBox(height: 10),
              const _DrivingLane(),
              const SizedBox(height: 10),
              _SpotGrid(spots: bottom, onSpotTap: onSpotTap),
            ],
          ],
        ),
      ),
    );
  }
}

class _OccupancyFloorPlan extends StatelessWidget {
  const _OccupancyFloorPlan({
    required this.plan,
    required this.spots,
    required this.onSpotTap,
    this.allowZoom = true,
  });

  final FloorPlanPreview plan;
  final List<ParkingSpot> spots;
  final ValueChanged<ParkingSpot> onSpotTap;
  final bool allowZoom;

  @override
  Widget build(BuildContext context) {
    final byId = {for (final spot in spots) spot.id: spot};
    final mapped = plan.spots
        .map((item) => (item: item, spot: byId[item.spotId]))
        .where((entry) => entry.spot != null)
        .toList();
    final mappedIds = mapped.map((entry) => entry.spot!.id).toSet();
    final unmapped = spots
        .where((spot) => !mappedIds.contains(spot.id))
        .toList();
    final diagram = AspectRatio(
      aspectRatio: 1.5,
      child: Stack(
        children: [
          const Positioned.fill(child: ColoredBox(color: Color(0xFF171B27))),
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, constraints) => Stack(
                children: [
                  for (final entry in mapped)
                    Positioned(
                      left: entry.item.x * constraints.maxWidth,
                      top: entry.item.y * constraints.maxHeight,
                      width: entry.item.width * constraints.maxWidth,
                      height: entry.item.height * constraints.maxHeight,
                      child: _PlanSpot(
                        spot: entry.spot!,
                        onTap: () => onSpotTap(entry.spot!),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: allowZoom
              ? InteractiveViewer(maxScale: 5, child: diagram)
              : diagram,
        ),
        if (unmapped.isNotEmpty) ...[
          const SizedBox(height: 12),
          const TrText('Spots outside the published plan'),
          const SizedBox(height: 8),
          _SpotGrid(spots: unmapped, onSpotTap: onSpotTap),
        ],
      ],
    );
  }
}

class _PlanSpot extends StatelessWidget {
  const _PlanSpot({required this.spot, required this.onTap});
  final ParkingSpot spot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = _spotColor(spot.availability);
    const radius = BorderRadius.all(Radius.circular(5));
    return Semantics(
      label: 'Spot ${spot.code}, ${spot.availability.label}',
      button: true,
      child: Material(
        color: Color.alphaBlend(
          color.withValues(alpha: .20),
          AppColors.surfaceAlt,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: color, width: 1.2),
        ),
        child: InkWell(
          key: Key('plan-spot-${spot.code}'),
          borderRadius: radius,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: TrText(
                  spot.code,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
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

class _SpotGrid extends StatelessWidget {
  const _SpotGrid({required this.spots, required this.onSpotTap});

  final List<ParkingSpot> spots;
  final ValueChanged<ParkingSpot> onSpotTap;

  @override
  Widget build(BuildContext context) {
    const spacing = 8.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = (constraints.maxWidth / 96).floor().clamp(3, 8).toInt();
        final width =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final spot in spots)
              SizedBox(
                width: width,
                child: SpotTile(spot: spot, onTap: () => onSpotTap(spot)),
              ),
          ],
        );
      },
    );
  }
}

class _DrivingLane extends StatelessWidget {
  const _DrivingLane();

  @override
  Widget build(BuildContext context) {
    const labelStyle = TextStyle(color: AppColors.textMuted, fontSize: 10.5);
    return Column(
      children: [
        Container(
          height: 44,
          decoration: BoxDecoration(
            color: AppColors.spotOccupied.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(6),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: const Row(
            children: [
              Expanded(child: Divider(color: AppColors.textSecondary)),
              Icon(
                Icons.arrow_forward_ios,
                size: 16,
                color: AppColors.textSecondary,
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        const Row(
          children: [
            TrText('ENTRY', style: labelStyle),
            Spacer(),
            TrText('EXIT', style: labelStyle),
          ],
        ),
      ],
    );
  }
}

class SpotTile extends StatelessWidget {
  const SpotTile({super.key, required this.spot, this.onTap});

  final ParkingSpot spot;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final availability = spot.availability;
    final borderColor = _spotColor(availability);
    final background = Color.alphaBlend(
      borderColor.withValues(alpha: .15),
      AppColors.surfaceAlt,
    );
    const foreground = AppColors.textPrimary;
    final label = spot.hasUnvalidatedOccupancy
        ? 'Unvalidated'
        : spot.guestSessionId != null &&
              availability == SpotAvailability.occupied
        ? 'Guest'
        : availability.label;

    return Semantics(
      button: true,
      label: 'Spot ${spot.code}, $label',
      child: Material(
        color: background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: borderColor, width: 1.6),
        ),
        child: InkWell(
          key: Key('spot-${spot.code}'),
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 6, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TrText(
                  spot.code,
                  style: TextStyle(
                    color: foreground,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: !spot.hasSensor
                            ? AppColors.textMuted
                            : spot.sensorReliable
                            ? AppColors.warning
                            : AppColors.danger,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: TrText(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: foreground, fontSize: 10.5),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: foreground, fontSize: 10.5),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows occupancy, reservation and sensor as separate rows (US05).
class SpotStateTable extends StatelessWidget {
  const SpotStateTable({super.key, required this.spot});

  final ParkingSpot spot;

  @override
  Widget build(BuildContext context) {
    final availabilityLabel = spot.bookable
        ? 'Bookable'
        : 'Not bookable · ${spot.availabilityReasonLabel}';
    final sensorDetails = [
      if (spot.sensorId.isNotEmpty) spot.sensorId,
      if (spot.sensorHealthReasonLabel.isNotEmpty)
        spot.sensorHealthReasonLabel,
    ].join(' · ');
    return SectionCard(
      children: [
        InfoRow(
          title: 'Physical occupancy',
          subtitle: spot.hasSensor
              ? 'Reported by the sensor'
              : 'No sensor assigned to this spot',
          trailing: spot.hasSensor ? spot.occupancy.label : 'Unknown',
        ),
        InfoRow(
          title: 'Sensor',
          subtitle: sensorDetails.isEmpty ? '—' : sensorDetails,
          trailing: spot.sensorHealth.label,
        ),
      ],
    );
  }
}

class SpotNotice extends StatelessWidget {
  const SpotNotice(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    return NoticeCard(icon: Icons.info_outline, message: message);
  }
}
