import 'package:spotgo_mobile_app/l10n/app_localizations.dart';

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../app/admin_navigation.dart';
import '../../app/app_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/evidence_image.dart';
import '../../core/widgets/cards.dart';
import '../../core/widgets/action_notice_sheet.dart';
import '../../core/widgets/choice_chip_bar.dart';
import '../../core/widgets/page_layout.dart';
import '../../core/widgets/state_views.dart';
import '../../core/widgets/status_badge.dart';
import '../../data/models/operational_alert.dart';
import '../../data/models/monitoring.dart' show ResolutionClassification;
import '../../data/models/parking_spot.dart';
import '../../data/repositories/monitoring_repository.dart';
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
  String? _evidenceError;
  Uint8List? _evidenceBytes;
  ResolutionClassification _classification = ResolutionClassification.other;
  bool _saving = false;
  bool _retryable = false;
  bool _acknowledgingCapacity = false;
  bool _uploadingEvidence = false;
  bool _loadingEvidence = false;
  bool _initialized = false;
  bool _actionCompleted = false;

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
    if (_formKey.currentState?.validate() != true) return;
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
      _retryable = false;
    });
    try {
      final updated = await admin.updateAlert(
        alert.id,
        classification: _classification.name,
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: TrText('Alert reviewed and left open.')),
      );
      Navigator.of(context).pop();
    } on ParkingRuleException catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error.message;
        _retryable = error.status == 409;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not update this alert. Please try again.';
        _retryable = false;
      });
    }
  }

  Future<void> _acknowledgeCapacity(
    AdminController admin,
    OperationalAlert alert,
  ) async {
    if (_acknowledgingCapacity) return;
    setState(() {
      _acknowledgingCapacity = true;
      _error = null;
    });
    try {
      await AppScope.of(context).monitoring.acknowledgeCapacityAlert(alert.id);
      await admin.refresh();
      if (mounted) Navigator.of(context).pop();
    } on MonitoringException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _acknowledgingCapacity = false);
    }
  }

  Future<void> _uploadEvidence(AdminController admin) async {
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (file == null || !mounted) return;
      final bytes = await file.readAsBytes();
      final contentType = file.mimeType ?? _detectImageContentType(bytes);
      final validationError = validateEvidenceImage(bytes, contentType);
      if (validationError != null) {
        setState(() => _evidenceError = validationError);
        return;
      }

      setState(() {
        _uploadingEvidence = true;
        _evidenceError = null;
      });
      await admin.uploadAlertEvidence(
        alertId: widget.alertId,
        bytes: bytes,
        contentType: contentType,
      );
      if (!mounted) return;
      setState(() => _evidenceBytes = Uint8List.fromList(bytes));
    } on ParkingRuleException catch (error) {
      if (!mounted) return;
      setState(() {
        _evidenceError = error.status == null
            ? error.message
            : '${error.message} (HTTP ${error.status})';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _evidenceError = 'Could not choose or upload an image.');
    } finally {
      if (mounted) setState(() => _uploadingEvidence = false);
    }
  }

  Future<void> _loadEvidence(AdminController admin) async {
    setState(() {
      _loadingEvidence = true;
      _evidenceError = null;
    });
    try {
      final bytes = await admin.alertEvidence(widget.alertId);
      if (mounted) setState(() => _evidenceBytes = Uint8List.fromList(bytes));
    } on ParkingRuleException catch (error) {
      if (!mounted) return;
      setState(() {
        _evidenceError = error.status == 404
            ? 'No evidence is attached to this alert.'
            : error.status == null
            ? error.message
            : '${error.message} (HTTP ${error.status})';
      });
    } catch (_) {
      if (mounted) setState(() => _evidenceError = 'Could not load evidence.');
    } finally {
      if (mounted) setState(() => _loadingEvidence = false);
    }
  }

  static String _classificationLabel(
    ResolutionClassification value,
  ) => switch (value) {
    ResolutionClassification.unauthorizedOccupancy => 'Unauthorized occupancy',
    ResolutionClassification.reservationReassigned => 'Reservation reassigned',
    ResolutionClassification.sensorRecovered => 'Sensor recovered',
    ResolutionClassification.falsePositive => 'False positive',
    ResolutionClassification.other => 'Other',
    ResolutionClassification.unknown => 'Unknown',
  };

  static String _detectImageContentType(List<int> bytes) {
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4e &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xff &&
        bytes[1] == 0xd8 &&
        bytes[2] == 0xff) {
      return 'image/jpeg';
    }
    return '';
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
                        Form(
                          key: _formKey,
                          child: Column(
                            children: [
                              DropdownButtonFormField<ResolutionClassification>(
                                key: const Key('alert-classification'),
                                isExpanded: true,
                                initialValue: _classification,
                                decoration: const InputDecoration(
                                  label: TrText('Resolution classification'),
                                ),
                                items: [
                                  for (final value
                                      in ResolutionClassification.values.where(
                                        (value) =>
                                            value !=
                                            ResolutionClassification.unknown,
                                      ))
                                    DropdownMenuItem(
                                      value: value,
                                      child: TrText(
                                        _classificationLabel(value),
                                      ),
                                    ),
                                ],
                                onChanged: _saving
                                    ? null
                                    : (value) {
                                        if (value != null) {
                                          setState(
                                            () => _classification = value,
                                          );
                                        }
                                      },
                              ),
                              TextFormField(
                                key: const Key('alert-action'),
                                controller: _actionController,
                                decoration: const InputDecoration(
                                  label: TrText('Action taken'),
                                  hint: TrText('Describe what you did'),
                                ),
                                minLines: 2,
                                maxLines: 4,
                                textCapitalization:
                                    TextCapitalization.sentences,
                                validator: (value) =>
                                    (value ?? '').trim().length <
                                        ParkingRules.minActionLength
                                    ? 'Describe the action taken (at least 5 characters)'
                                    : null,
                              ),
                            ],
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
                          if (_retryable)
                            TextButton.icon(
                              onPressed: _saving
                                  ? null
                                  : () async {
                                      await admin.refresh();
                                      if (mounted) {
                                        setState(() {
                                          _error = null;
                                          _retryable = false;
                                        });
                                      }
                                    },
                              icon: const Icon(Icons.refresh),
                              label: const TrText('Refresh and try again'),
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
                      ] else if (alert.type == AlertType.highOccupancy) ...[
                        const NoticeCard(
                          message:
                              'Capacity alerts can only be acknowledged. '
                              'They resolve automatically after occupancy '
                              'falls below the threshold.',
                        ),
                        if (alert.status == AlertStatus.open) ...[
                          if (_error != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              _error!,
                              style: const TextStyle(color: AppColors.danger),
                            ),
                          ],
                          const SizedBox(height: 12),
                          OutlinedButton(
                            onPressed: _acknowledgingCapacity
                                ? null
                                : () => _acknowledgeCapacity(admin, alert),
                            child: _acknowledgingCapacity
                                ? const CircularProgressIndicator()
                                : const Text('Acknowledge capacity alert'),
                          ),
                        ],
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
                      if (alert.type != AlertType.highOccupancy) ...[
                        const SectionTitle('Evidence'),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              key: const Key('alert-upload-evidence'),
                              onPressed: _uploadingEvidence
                                  ? null
                                  : () => _uploadEvidence(admin),
                              icon: _uploadingEvidence
                                  ? const SizedBox.square(
                                      dimension: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.add_photo_alternate_outlined,
                                    ),
                              label: const Text('Choose image'),
                            ),
                            OutlinedButton.icon(
                              key: const Key('alert-view-evidence'),
                              onPressed: _loadingEvidence
                                  ? null
                                  : () => _loadEvidence(admin),
                              icon: _loadingEvidence
                                  ? const SizedBox.square(
                                      dimension: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.image_outlined),
                              label: const Text('View evidence'),
                            ),
                          ],
                        ),
                        if (_evidenceError != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            _evidenceError!,
                            style: const TextStyle(color: AppColors.danger),
                          ),
                        ],
                        if (_evidenceBytes != null) ...[
                          const SizedBox(height: 12),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.memory(
                              _evidenceBytes!,
                              key: const Key('alert-evidence-image'),
                              fit: BoxFit.contain,
                            ),
                          ),
                        ],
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
