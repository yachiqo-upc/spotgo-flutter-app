import 'package:spotgo_mobile_app/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

import '../../app/admin_navigation.dart';
import '../../app/app_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/cards.dart';
import '../../core/widgets/action_notice_sheet.dart';
import '../../core/widgets/choice_chip_bar.dart';
import '../../core/widgets/page_layout.dart';
import '../../core/widgets/state_views.dart';
import '../../core/widgets/status_badge.dart';
import '../../data/models/operational_alert.dart';
import '../../data/models/parking_spot.dart';
import '../../domain/parking_rules.dart';
import '../../state/admin_controller.dart';
import 'alert_widgets.dart';
import '../occupancy/spot_report_screen.dart';

class AlertDetailScreen extends StatefulWidget {
  const AlertDetailScreen({super.key, required this.alertId});

  final String alertId;

  @override
  State<AlertDetailScreen> createState() => _AlertDetailScreenState();
}

class _AlertDetailScreenState extends State<AlertDetailScreen> {
  final _formKey = GlobalKey<FormState>();
  final _actionController = TextEditingController();
  String? _error;
  bool _actionCompleted = false;
  bool _saving = false;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    final alert = AdminScope.of(context).alertById(widget.alertId);
    if (alert == null) return;
    _actionController.text = alert.actionTaken ?? '';
    _initialized = true;
  }

  @override
  void dispose() {
    _actionController.dispose();
    super.dispose();
  }

  bool _isManualReport(OperationalAlert alert) =>
      alert.type == AlertType.spotMaintenance ||
      alert.type == AlertType.spotProblem;

  bool _hasDirectResolution(OperationalAlert alert) =>
      _isManualReport(alert) || alert.spotId != null;

  Future<void> _submit(AdminController admin, OperationalAlert alert) async {
    if (_saving || !alert.isPending) return;
    final manual = _isManualReport(alert);
    final resolved = _hasDirectResolution(alert) || _actionCompleted;
    if (resolved && _formKey.currentState?.validate() != true) {
      return;
    }
    if (resolved &&
        (alert.occupancyAlertId != null || !manual && alert.spotId != null)) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const TrText('Confirm resolution'),
          content: TrText(
            alert.sensorOrigin
                ? 'Confirm that you verified the sensor is working again.'
                : 'Confirm that the occupancy issue has been handled.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const TrText('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const TrText('Confirm'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final updated = await admin.updateAlert(
        alert.id,
        classification: 'Other',
        action: _actionController.text.trim(),
        actionCompleted: resolved,
      );
      if (!mounted) return;
      if (resolved) {
        final back = await showActionNoticeSheet(
          context,
          title: 'Alert marked as resolved',
          message: 'The incident was reviewed and marked as resolved.',
          status: 'Alert resolved',
          statusColor: AppColors.success,
          action: 'Back to alerts',
          detail: SectionCard(
            children: [
              InfoRow(title: alert.title, subtitle: alert.description),
              if (updated.actionTaken case final action?)
                InfoRow(title: 'Action taken', subtitle: action),
            ],
          ),
        );
        if (!mounted) return;
        if (back == true) {
          Navigator.of(context).pop();
        } else {
          setState(() => _saving = false);
        }
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: TrText('Alert reviewed and left open.')));
      Navigator.of(context).pop();
    } on ParkingRuleException catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not update this alert. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final admin = AdminScope.of(context);
    final alert = admin.alertById(widget.alertId);
    final spot = admin.spotById(alert?.spotId ?? '');
    return Scaffold(
      appBar: AppBar(title: const TrText('Alert detail')),
      body: alert == null
          ? const Center(
              child: EmptyView(
                title: 'Alert not found',
                message: 'It may have been removed during a refresh.',
              ),
            )
          : SafeArea(
              child: SingleChildScrollView(
                child: PageContainer(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _severityHeader(context, alert),
                      const SizedBox(height: 14),
                      _details(admin, alert),
                      const SizedBox(height: 14),
                      if (_isManualReport(alert) ||
                          alert.type.category == AlertCategory.sensor) ...[
                        NoticeCard(message: alert.description),
                        const SizedBox(height: 14),
                      ],
                      if (alert.isPending) ...[
                        if (alert.type == AlertType.spotMaintenance)
                          InfoRow(
                            title: 'Assigned worker',
                            subtitle: alert.assignedWorker ?? '—',
                          ),
                        if (alert.type != AlertType.spotMaintenance &&
                            spot != null &&
                            spot.operationalStatus ==
                                SpotOperationalStatus.active) ...[
                          OutlinedButton(
                            onPressed: _saving
                                ? null
                                : () => pushAdminPage<void>(
                                    context,
                                    SpotReportScreen(spot: spot, report: alert),
                                  ),
                            child: const TrText('Start maintenance'),
                          ),
                          const SizedBox(height: 14),
                        ],
                        const SectionTitle('Resolution'),
                        if (_hasDirectResolution(alert) || _actionCompleted)
                          Form(
                            key: _formKey,
                            child: TextFormField(
                              key: const Key('alert-action'),
                              controller: _actionController,
                              decoration: const InputDecoration(
                                label: TrText('Action taken'),
                                hint: TrText('Describe what you did'),
                              ),
                              minLines: 2,
                              maxLines: 4,
                              textCapitalization: TextCapitalization.sentences,
                              validator: (value) =>
                                  (value ?? '').trim().length <
                                      ParkingRules.minActionLength
                                  ? 'Describe the action taken (at least 5 characters)'
                                  : null,
                            ),
                          ),
                        const SizedBox(height: 14),
                        if (!_hasDirectResolution(alert)) ...[
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              SelectableChip(
                                label: 'Reviewed',
                                selected: !_actionCompleted,
                                enabled: !_saving,
                                onTap: () =>
                                    setState(() => _actionCompleted = false),
                              ),
                              SelectableChip(
                                label: 'Resolved',
                                selected: _actionCompleted,
                                enabled: !_saving,
                                onTap: () =>
                                    setState(() => _actionCompleted = true),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          const NoticeCard(
                            message:
                                'Marking this alert as reviewed records that you saw it. '
                                'It stays open until the issue is resolved.',
                          ),
                        ],
                        if (!_isManualReport(alert) && alert.spotId != null)
                          NoticeCard(
                            message: alert.sensorOrigin
                                ? 'Mark as resolved after verifying the sensor has recovered.'
                                : 'Mark as resolved after handling the occupancy issue at the spot.',
                          ),
                        if (_error != null) ...[
                          const SizedBox(height: 12),
                          TrText(
                            _error!,
                            style: const TextStyle(color: AppColors.danger),
                          ),
                        ],
                        const SizedBox(height: 14),
                        FilledButton(
                          key: const Key('alert-submit'),
                          onPressed: _saving
                              ? null
                              : () => _submit(admin, alert),
                          child: _saving
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: AppColors.onPrimary,
                                  ),
                                )
                              : TrText(
                                  _hasDirectResolution(alert) ||
                                          _actionCompleted
                                      ? 'Mark alert as resolved'
                                      : 'Mark as reviewed',
                                ),
                        ),
                      ] else ...[
                        const SectionTitle('Resolution'),
                        SectionCard(
                          children: [
                            InfoRow(
                              title: 'Action taken',
                              subtitle: alert.actionTaken ?? '—',
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        const NoticeCard(
                          message: 'This alert is resolved and read only.',
                        ),
                      ],
                      const SectionTitle('History'),
                      SectionCard(
                        children: [
                          for (final event in alert.history)
                            InfoRow(
                              title: event.description,
                              subtitle:
                                  '${event.actor} · '
                                  '${Formatters.dayAndTime(event.at, admin.now)}',
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  Widget _severityHeader(BuildContext context, OperationalAlert alert) {
    final tone = alertSeverityTone(alert.severity);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tone.background,
        borderRadius: BorderRadius.circular(AppTheme.radius),
      ),
      child: Row(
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
    );
  }

  Widget _details(AdminController admin, OperationalAlert alert) {
    final zone = admin.zoneById(alert.zoneId);
    final zoneName = zone == null
        ? admin.facilityName
        : '${zone.name} · ${zone.district}';
    return SectionCard(
      children: [
        InfoRow(title: 'Assigned parking zone', subtitle: zoneName),
        InfoRow(
          title: 'Affected item',
          subtitle: alert.spotCode == null
              ? 'Facility-wide alert'
              : 'Spot ${alert.spotCode}',
        ),
        InfoRow(title: 'Source', subtitle: alert.source),
        InfoRow(
          title: 'Detected',
          subtitle: Formatters.dayAndTime(alert.detectedAt, admin.now),
          trailing: Formatters.relative(alert.detectedAt, admin.now),
        ),
      ],
    );
  }
}
