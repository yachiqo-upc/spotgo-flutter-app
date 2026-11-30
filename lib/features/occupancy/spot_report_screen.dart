import 'package:spotgo_mobile_app/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/widgets/cards.dart';
import '../../data/models/parking_spot.dart';
import '../../data/models/operational_alert.dart';
import '../../data/remote/spotgo_api.dart';
import '../../domain/parking_rules.dart';
import '../shell/employees_screen.dart'
    show noEmployeesMessage, employeeRoleName;

class SpotReportScreen extends StatefulWidget {
  const SpotReportScreen({super.key, required this.spot, this.report});

  final ParkingSpot spot;
  final OperationalAlert? report;
  bool get maintenance => report != null;

  @override
  State<SpotReportScreen> createState() => _SpotReportScreenState();
}

class _SpotReportScreenState extends State<SpotReportScreen> {
  static const _reasons = {
    'UNAUTHORIZED_OCCUPANCY': 'Unauthorized occupancy',
    'CLEANING': 'Cleaning',
    'LEAK': 'Leak',
    'ELECTRICAL': 'Electrical',
    'DAMAGE': 'Damage',
    'OBSTRUCTION': 'Obstruction',
    'SENSOR': 'Sensor failure',
    'OTHER': 'Other',
  };
  static const _levels = {
    'LOW': 'Low',
    'MEDIUM': 'Medium',
    'HIGH': 'High',
    'CRITICAL': 'Critical',
  };
  static const _failureTypes = {
    'UNAUTHORIZED_OCCUPANCY': [
      'Unauthorized vehicle',
      'Vehicle in the wrong spot',
      'Unregistered guest vehicle',
      'Other',
    ],
    'CLEANING': ['Trash or debris', 'Liquid spill', 'Oil spill', 'Other'],
    'LEAK': ['Water leak', 'Drain overflow', 'Other'],
    'ELECTRICAL': [
      'Lighting out',
      'Power outage',
      'Exposed wiring',
      'Charger fault',
      'Other',
    ],
    'DAMAGE': [
      'Damaged pavement',
      'Damaged signage',
      'Damaged barrier',
      'Other',
    ],
    'OBSTRUCTION': [
      'Vehicle blocking access',
      'Object blocking access',
      'Other',
    ],
    'SENSOR': [
      'Sensor offline',
      'Power failure',
      'Connectivity issue',
      'Incorrect reading',
      'Hardware damage',
      'Other',
    ],
    'OTHER': ['Ventilation', 'Access issue', 'Other'],
  };
  final _form = GlobalKey<FormState>();
  final _details = TextEditingController();
  Future<List<Json>>? _workers;
  String? _workerId;
  String? _reason;
  String? _failureType;
  String _severity = 'MEDIUM';
  bool _saving = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.maintenance) {
      _workers ??= AdminScope.of(context).liveParking!.spotWorkers();
    }
  }

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await action();
    } on ParkingRuleException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not save. Try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final admin = AdminScope.of(context);
    await _run(() async {
      final report = widget.report;
      if (report != null) {
        await admin.liveParking!.startSpotMaintenance(
          report.id,
          _workerId!,
          automatic: report.type != AlertType.spotProblem,
        );
      } else {
        await admin.liveParking!.reportSpot({
          'spotId': widget.spot.id,
          'kind': 'PROBLEM',
          'reason': _reason == 'UNAUTHORIZED_OCCUPANCY' ? 'OTHER' : _reason,
          if (_reason == 'UNAUTHORIZED_OCCUPANCY') 'subject': _reasons[_reason],
          'failureType': _failureType,
          'details': _details.text.trim(),
          'severity': _severity,
        });
      }
      await admin.refreshAfterChange();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: TrText('Saved in Operational alerts')),
      );
      Navigator.pop(context);
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: TrText(
        widget.maintenance ? 'Start maintenance' : 'Report a spot problem',
      ),
    ),
    body: SafeArea(
      child: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TrText(
              'Spot ${widget.spot.code}',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 16),
            if (widget.report case final report?)
              NoticeCard(message: report.description)
            else
              DropdownButtonFormField<String>(
                initialValue: _reason,
                isExpanded: true,
                decoration: const InputDecoration(label: TrText('Reason')),
                items: [
                  for (final entry in _reasons.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      child: TrText(entry.value),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (value) => setState(() {
                        _reason = value;
                        _failureType = null;
                      }),
                validator: (value) => value == null ? 'Choose a reason' : null,
              ),
            if (!widget.maintenance && _reason != null) ...[
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                key: ValueKey(_reason),
                initialValue: _failureType,
                isExpanded: true,
                decoration: const InputDecoration(label: TrText('Failure type')),
                items: [
                  for (final type in _failureTypes[_reason]!)
                    DropdownMenuItem(value: type, child: TrText(type)),
                ],
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _failureType = value),
                validator: (value) =>
                    value == null ? 'Choose a failure type' : null,
              ),
            ],
            const SizedBox(height: 14),
            if (widget.maintenance)
              FutureBuilder(
                future: _workers,
                builder: (context, snapshot) {
                  final workers = snapshot.data ?? const <Json>[];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (snapshot.hasError)
                        TextButton(
                          onPressed: _saving
                              ? null
                              : () {
                                  final repository = AdminScope.of(context)
                                      .liveParking!;
                                  setState(
                                    () => _workers = repository.spotWorkers(),
                                  );
                                },
                          child: const TrText('Retry loading staff'),
                        )
                      else if (snapshot.connectionState ==
                          ConnectionState.waiting)
                        const LinearProgressIndicator()
                      else if (workers.isEmpty)
                        const NoticeCard(message: noEmployeesMessage)
                      else
                        DropdownButtonFormField<String>(
                          key: ValueKey(_workerId),
                          initialValue:
                              workers.any((worker) => worker['id'] == _workerId)
                              ? _workerId
                              : null,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            label: TrText('Assigned worker'),
                          ),
                          hint: TrText(
                            workers.isEmpty
                                ? 'Add a worker first'
                                : 'Select a worker',
                          ),
                          items: [
                            for (final worker in workers)
                              DropdownMenuItem(
                                value: worker['id'] as String,
                                child: TrText(
                                  '${worker['name']} · ${employeeRoleName(worker)}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: _saving || workers.isEmpty
                              ? null
                              : (value) => setState(() => _workerId = value),
                          validator: (value) =>
                              value == null ? 'Assign a worker' : null,
                        ),
                    ],
                  );
                },
              )
            else
              DropdownButtonFormField<String>(
                initialValue: _severity,
                decoration: const InputDecoration(label: TrText('Severity')),
                items: [
                  for (final entry in _levels.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      child: TrText(entry.value),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _severity = value ?? _severity),
              ),
            const SizedBox(height: 14),
            if (!widget.maintenance)
              TextFormField(
                controller: _details,
                maxLines: 3,
                maxLength: 500,
                enabled: !_saving,
                decoration: InputDecoration(
                  label: TrText(_failureType == 'Other'
                      ? 'Describe the reason'
                      : 'Notes (optional)'),
                ),
                validator: (value) =>
                    (_reason == 'OTHER' || _failureType == 'Other') &&
                        (value ?? '').trim().isEmpty
                    ? 'Describe the reason'
                    : null,
              ),
            if (_error case final message?)
              NoticeCard(message: message, icon: Icons.error_outline),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _saving || widget.maintenance && _workerId == null
                  ? null
                  : () => _submit(),
              child: TrText(
                _saving
                    ? 'Saving…'
                    : widget.maintenance
                    ? 'Start maintenance'
                    : 'Submit report',
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
