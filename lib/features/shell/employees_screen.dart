import 'package:spotgo_mobile_app/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

import '../../app/admin_navigation.dart';
import '../../app/app_scope.dart';
import '../../core/widgets/cards.dart';
import '../../core/widgets/page_layout.dart';
import '../../core/widgets/section_tabs.dart';
import '../../core/widgets/status_badge.dart';
import '../../data/models/employee_assignment.dart';
import '../../data/models/parking_spot.dart';
import '../../data/remote/spotgo_api.dart';
import '../../domain/parking_rules.dart';
import '../occupancy/occupancy_screen.dart';

const employeeRoles = {
  'CLEANING': 'Cleaning',
  'TECHNICIAN': 'Technician',
  'GENERAL': 'General services',
  'SECURITY': 'Security',
  'ATTENDANT': 'Parking attendant',
  'SUPERVISOR': 'Supervisor',
  'VALET': 'Valet',
  'OTHER': 'Other',
};

const noEmployeesMessage =
    'No employees available. Add or edit employees in:\nMore → Employees';

String employeeRoleName(Json employee) =>
    employee['roleLabel'] as String? ?? employeeRoles[employee['role']] ?? '';

Future<String?> _pickOption(
  BuildContext context,
  String title,
  Map<String, String> options,
  String? selected, {
  Map<String, String> subtitles = const {},
}) => showModalBottomSheet<String>(
  context: context,
  showDragHandle: true,
  builder: (sheet) => SafeArea(
    child: ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: TrText(title, style: Theme.of(sheet).textTheme.titleLarge),
        ),
        for (final option in options.entries)
          ListTile(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            selected: selected == option.key,
            title: TrText(option.value),
            subtitle: subtitles.containsKey(option.key)
                ? TrText(subtitles[option.key]!)
                : null,
            trailing: selected == option.key
                ? const Icon(Icons.check_rounded)
                : null,
            onTap: () => Navigator.of(sheet).pop(option.key),
          ),
      ],
    ),
  ),
);

class _SelectionField extends StatelessWidget {
  const _SelectionField({required this.label, required this.value, this.onTap});
  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: ListTile(
      title: TrText(label, style: Theme.of(context).textTheme.labelMedium),
      subtitle: TrText(value, style: Theme.of(context).textTheme.bodyLarge),
      trailing: const Icon(Icons.unfold_more_rounded, size: 20),
      onTap: onTap,
    ),
  );
}

String _timeLabel(BuildContext context, int minute) =>
    TimeOfDay(hour: minute ~/ 60 % 24, minute: minute % 60).format(context);

String employeeAssignmentHours(BuildContext context, EmployeeAssignment item) =>
    '${_timeLabel(context, item.startMinute)} – ${_timeLabel(context, item.endMinute)}';

class EmployeesScreen extends StatefulWidget {
  const EmployeesScreen({super.key});

  @override
  State<EmployeesScreen> createState() => _EmployeesScreenState();
}

class _EmployeesScreenState extends State<EmployeesScreen> {
  Future<List<Json>>? _employees;
  Future<List<EmployeeAssignment>>? _assignments;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final repository = AdminScope.of(context).liveParking!;
    _employees ??= repository.spotWorkers();
    _assignments ??= repository.staffAssignments();
  }

  Future<void> _editEmployee([Json? employee]) async {
    final admin = AdminScope.of(context);
    final saved = await pushAdminPage<bool>(
      context,
      _EmployeeEditor(employee: employee),
    );
    if (saved != true || !mounted) return;
    setState(() {
      _employees = admin.liveParking!.spotWorkers();
      _assignments = admin.liveParking!.staffAssignments();
    });
    await admin.refreshAfterChange();
  }

  Future<void> _removeAssignment(EmployeeAssignment assignment) async {
    final admin = AdminScope.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const TrText('Remove assignment?'),
        content: TrText(
          'Release spot ${assignment.spotCode} from the schedule for ${assignment.employee}.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const TrText('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const TrText('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await admin.releaseEmployeeSpot(assignment);
      if (!mounted) return;
      setState(() => _assignments = admin.liveParking!.staffAssignments());
    } on ParkingRuleException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: TrText(error.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final admin = AdminScope.of(context);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const TrText('Employees'),
          bottom: const SectionTabs(['Directory', 'Assigned spots']),
        ),
        body: SafeArea(
          child: TabBarView(
            children: [
              FutureBuilder(
                future: _employees,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return Center(
                      child: TextButton(
                        onPressed: () => setState(
                          () => _employees = admin.liveParking!.spotWorkers(),
                        ),
                        child: const TrText('Retry loading employees'),
                      ),
                    );
                  }
                  final employees = snapshot.data ?? const <Json>[];
                  return ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      for (final employee in employees)
                        Card(
                          child: ListTile(
                            leading: const Icon(Icons.person_outline),
                            title: TrText(employee['name'] as String),
                            subtitle: TrText(employeeRoleName(employee)),
                            trailing: IconButton(
                              tooltip: context.tr('Edit employee'),
                              onPressed: () => _editEmployee(employee),
                              icon: const Icon(Icons.edit_outlined),
                            ),
                          ),
                        ),
                      if (employees.isEmpty)
                        const NoticeCard(
                          message: 'No employees registered yet.',
                        ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: () => _editEmployee(),
                        icon: const Icon(Icons.person_add_outlined),
                        label: const TrText('Add employee'),
                      ),
                    ],
                  );
                },
              ),
              FutureBuilder(
                future: _assignments,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return Center(
                      child: TextButton(
                        onPressed: () => setState(
                          () => _assignments = admin.liveParking!
                              .staffAssignments(),
                        ),
                        child: const TrText('Retry loading assignments'),
                      ),
                    );
                  }
                  final assignments =
                      snapshot.data ?? const <EmployeeAssignment>[];
                  return ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (assignments.isEmpty)
                        const NoticeCard(
                          message: 'Choose a spot in Live Occupancy to assign it to an employee.',
                        ),
                      for (final item in assignments)
                        Card(
                          child: ListTile(
                            onTap: () async {
                              final spot = admin.spotById(item.spotId);
                              if (spot != null) {
                                await showSpotDetails(
                                  context,
                                  spot,
                                  scheduledAssignment: item,
                                );
                                if (mounted) {
                                  setState(
                                    () => _assignments = admin.liveParking!
                                        .staffAssignments(),
                                  );
                                }
                              }
                            },
                            title: TrText(
                              'Spot ${item.spotCode} · ${item.employee}',
                            ),
                            subtitle: TrText(
                              '${admin.zoneById(item.zoneId)?.name ?? ''} · ${item.days.map((day) => context.tr(EmployeeAssignment.dayNames[day - 1])).join(', ')}\n'
                              '${employeeAssignmentHours(context, item)}',
                            ),
                            leading: Icon(
                              Icons.badge_outlined,
                              color: item.activeNow
                                  ? BadgeTone.employee.foreground
                                  : null,
                            ),
                            trailing: IconButton(
                              tooltip: context.tr('Remove assignment'),
                              onPressed: () => _removeAssignment(item),
                              icon: const Icon(Icons.event_busy_outlined),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmployeeEditor extends StatefulWidget {
  const _EmployeeEditor({this.employee});
  final Json? employee;

  @override
  State<_EmployeeEditor> createState() => _EmployeeEditorState();
}

class _EmployeeEditorState extends State<_EmployeeEditor> {
  late final _name = TextEditingController(
    text: widget.employee?['name'] as String?,
  );
  late final _otherRole = TextEditingController(
    text: widget.employee?['roleLabel'] as String? ?? '',
  );
  late String _role = _initialRole();
  bool _saving = false;
  String? _error;

  String _initialRole() {
    final label = widget.employee?['roleLabel'] as String?;
    if (label == null) return widget.employee?['role'] as String? ?? 'GENERAL';
    return employeeRoles.entries
            .where((entry) => entry.value == label)
            .firstOrNull
            ?.key ??
        'OTHER';
  }

  @override
  void dispose() {
    _name.dispose();
    _otherRole.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter the employee name.');
      return;
    }
    final roleLabel = switch (_role) {
      'CLEANING' || 'TECHNICIAN' || 'GENERAL' => null,
      'OTHER' => _otherRole.text.trim(),
      _ => employeeRoles[_role],
    };
    if (_role == 'OTHER' && (roleLabel?.isEmpty ?? true)) {
      setState(() => _error = 'Enter a role name.');
      return;
    }
    final role = roleLabel == null ? _role : 'GENERAL';
    final repository = AdminScope.of(context).liveParking!;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final id = widget.employee?['id'] as String?;
      if (id == null) {
        await repository.addSpotWorker(name, role, roleLabel: roleLabel);
      } else {
        await repository.editSpotWorker(id, name, role, roleLabel: roleLabel);
      }
      if (mounted) Navigator.of(context).pop(true);
    } on ParkingRuleException catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not save the employee.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: TrText(widget.employee == null ? 'Add employee' : 'Edit employee'),
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          TextField(
            controller: _name,
            maxLength: 100,
            enabled: !_saving,
            decoration: const InputDecoration(
              label: TrText('Name'),
              counterText: '',
            ),
          ),
          const SizedBox(height: 12),
          _SelectionField(
            label: 'Role',
            value: employeeRoles[_role]!,
            onTap: _saving
                ? null
                : () async {
                    final role = await _pickOption(
                      context,
                      'Choose a role',
                      employeeRoles,
                      _role,
                    );
                    if (mounted && role != null) setState(() => _role = role);
                  },
          ),
          if (_role == 'OTHER') ...[
            const SizedBox(height: 12),
            TextField(
              controller: _otherRole,
              maxLength: 80,
              enabled: !_saving,
              decoration: const InputDecoration(
                label: TrText('Custom role'),
                counterText: '',
              ),
            ),
          ],
          if (_error case final message?) ...[
            const SizedBox(height: 12),
            NoticeCard(message: message),
          ],
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: const TrText('Save'),
          ),
        ],
      ),
    ),
  );
}

class AssignEmployeeSpotScreen extends StatefulWidget {
  const AssignEmployeeSpotScreen({
    super.key,
    required this.spot,
    this.assignment,
  });
  final ParkingSpot spot;
  final EmployeeAssignment? assignment;

  @override
  State<AssignEmployeeSpotScreen> createState() =>
      _AssignEmployeeSpotScreenState();
}

class _AssignEmployeeSpotScreenState extends State<AssignEmployeeSpotScreen> {
  Future<List<Json>>? _employees;
  String? _employeeId;
  final _days = <int>{};
  int _start = 480;
  int _end = 1080;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.assignment case final assignment?) {
      _employeeId = assignment.workerId;
      _days.addAll(assignment.days);
      _start = assignment.startMinute;
      _end = assignment.endMinute;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _employees ??= AdminScope.of(context).liveParking!.spotWorkers();
  }

  Future<void> _pick(bool start) async {
    final minute = start ? _start : _end;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
    );
    if (!mounted || time == null) return;
    setState(() {
      final picked = time.hour * 60 + time.minute;
      if (start) {
        _start = picked;
      } else {
        _end = picked;
      }
    });
  }

  Future<void> _save() async {
    if (_saving || _employeeId == null || _days.isEmpty) return;
    if (_start >= _end) {
      setState(() => _error = 'Choose an end time after the start time.');
      return;
    }
    final admin = AdminScope.of(context);
    final current = admin.spotById(widget.spot.id);
    final zone = admin.zoneById(widget.spot.zoneId);
    if (zone?.allowsStaffAssignments != true ||
        (widget.assignment == null && current?.canStartGuestSession != true)) {
      setState(() => _error = 'This spot is no longer available for staff.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await admin.liveParking!.assignStaffSpot({
        'spotId': widget.spot.id,
        'workerId': _employeeId,
        'days': _days.toList()..sort(),
        'startMinute': _start,
        'endMinute': _end,
      }, assignmentId: widget.assignment?.id);
      await admin.refreshAfterChange();
      if (mounted) Navigator.of(context).pop();
    } on ParkingRuleException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not save the assignment.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: TrText(
        widget.assignment == null
            ? 'Assign spot to employee'
            : 'Edit employee assignment',
      ),
    ),
    body: SafeArea(
      child: FutureBuilder(
        future: _employees,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: TextButton(
                onPressed: () => setState(
                  () =>
                      _employees = AdminScope.of(context).liveParking!
                          .spotWorkers(),
                ),
                child: const TrText('Retry loading employees'),
              ),
            );
          }
          final workers = snapshot.data ?? const <Json>[];
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TrText(
                'Spot ${widget.spot.code}',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              if (workers.isEmpty)
                const NoticeCard(message: noEmployeesMessage)
              else ...[
                _SelectionField(
                  label: 'Employee',
                  value:
                      workers
                              .where((worker) => worker['id'] == _employeeId)
                              .firstOrNull?['name']
                          as String? ??
                      'Choose an employee',
                  onTap: _saving
                      ? null
                      : () async {
                          final employee = await _pickOption(
                            context,
                            'Choose an employee',
                            {
                              for (final worker in workers)
                                worker['id'] as String:
                                    worker['name'] as String,
                            },
                            _employeeId,
                            subtitles: {
                              for (final worker in workers)
                                worker['id'] as String: employeeRoleName(
                                  worker,
                                ),
                            },
                          );
                          if (mounted && employee != null) {
                            setState(() => _employeeId = employee);
                          }
                        },
                ),
                const SectionTitle('Repeats weekly · Lima time'),
                Wrap(
                  spacing: 6,
                  children: [
                    for (var day = 1; day <= 7; day++)
                      FilterChip(
                        label: TrText(EmployeeAssignment.dayNames[day - 1]),
                        selected: _days.contains(day),
                        showCheckmark: false,
                        onSelected: _saving
                            ? null
                            : (selected) => setState(() {
                                if (selected) {
                                  _days.add(day);
                                } else {
                                  _days.remove(day);
                                }
                              }),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _saving ? null : () => _pick(true),
                        child: TrText('From ${_timeLabel(context, _start)}'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _saving ? null : () => _pick(false),
                        child: TrText('Until ${_timeLabel(context, _end)}'),
                      ),
                    ),
                  ],
                ),
                if (_error case final message?) NoticeCard(message: message),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _saving || _employeeId == null || _days.isEmpty
                      ? null
                      : _save,
                  child: TrText(
                    _saving
                        ? 'Saving…'
                        : widget.assignment == null
                        ? 'Assign spot'
                        : 'Save changes',
                  ),
                ),
              ],
            ],
          );
        },
      ),
    ),
  );
}
