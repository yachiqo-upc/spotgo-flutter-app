import 'package:spotgo_mobile_app/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

import '../../core/utils/formatters.dart';
import '../../core/widgets/status_badge.dart';
import '../../data/models/operational_alert.dart';

BadgeTone alertSeverityTone(AlertSeverity severity) => switch (severity) {
  AlertSeverity.critical => BadgeTone.critical,
  AlertSeverity.high => BadgeTone.danger,
  AlertSeverity.medium => BadgeTone.warning,
  AlertSeverity.info => BadgeTone.info,
  AlertSeverity.low => BadgeTone.neutral,
};

class AlertCard extends StatelessWidget {
  const AlertCard({
    super.key,
    required this.alert,
    required this.now,
    required this.onTap,
  });

  final OperationalAlert alert;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tone = alertSeverityTone(alert.severity);
    final inMaintenance =
        alert.isPending && alert.type == AlertType.spotMaintenance;
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: tone.foreground.withValues(alpha: .40)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TrText(
                      alert.title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(width: 8),
                  StatusBadge(label: alert.severity.label, tone: tone),
                ],
              ),
              const SizedBox(height: 8),
              if (alert.spotCode case final code?) ...[
                TrText(
                  'Spot $code',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 4),
              ],
              TrText(
                alert.reportReason == null
                    ? alert.description
                    : [alert.reportReason!, ?alert.failureType].join(' · '),
                style: Theme.of(context).textTheme.bodyMedium,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (alert.reportNote case final note?
                  when note.trim().isNotEmpty) ...[
                const SizedBox(height: 4),
                TrText(
                  note,
                  style: Theme.of(context).textTheme.bodySmall,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TrText(
                      Formatters.relative(alert.detectedAt, now),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  if (inMaintenance || alert.status != AlertStatus.open)
                    StatusBadge(
                      label: inMaintenance
                          ? 'In maintenance'
                          : alert.status.label,
                      tone: alert.status == AlertStatus.resolved
                          ? BadgeTone.success
                          : BadgeTone.plain,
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
