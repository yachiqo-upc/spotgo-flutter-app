import 'package:spotgo_mobile_app/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

import '../../app/admin_navigation.dart';
import '../../app/app_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/cards.dart';
import '../../core/widgets/choice_chip_bar.dart';
import '../../core/widgets/page_layout.dart';
import '../../core/widgets/state_views.dart';
import '../../core/widgets/status_badge.dart';
import '../../data/models/parking_spot.dart';
import '../../data/models/employee_assignment.dart';
import '../../data/models/operational_alert.dart';
import '../../data/remote/remote_parking_repository.dart';
import '../../domain/parking_rules.dart';
import '../guests/new_guest_session_screen.dart';
import '../alerts/alert_detail_screen.dart';
import '../alerts/alert_widgets.dart';
import '../shell/account_sheet.dart';
import '../shell/employees_screen.dart';
import 'spot_widgets.dart';
import 'spot_report_screen.dart';

enum SpotFilter { available, issues, standard, ev, covered, accessible }

/// Live occupancy map grouped by zone (mockup 16, US05 and US07 scenario 2).
class OccupancyScreen extends StatefulWidget {
  const OccupancyScreen({super.key});

  @override
  State<OccupancyScreen> createState() => _OccupancyScreenState();
}

class _SpotProblemCarousel extends StatefulWidget {
  const _SpotProblemCarousel({required this.reports, required this.onOpen});

  final List<OperationalAlert> reports;
  final ValueChanged<OperationalAlert> onOpen;

  @override
  State<_SpotProblemCarousel> createState() => _SpotProblemCarouselState();
}

class _SpotProblemCarouselState extends State<_SpotProblemCarousel> {
  String? _selected;
  double _drag = 0;

  @override
  Widget build(BuildContext context) {
    final reports = widget.reports;
    final selected = reports.indexWhere((report) => report.id == _selected);
    final index = selected < 0 ? 0 : selected;
    final report = reports[index];
    final multiple = reports.length > 1;
    final title =
        report.sensorOrigin || report.type.category == AlertCategory.sensor
        ? 'Sensor issue'
        : report.type == AlertType.spotProblem ||
              report.type == AlertType.spotMaintenance
        ? 'Spot report'
        : 'Occupancy issue';

    void move(int step) {
      final next = index + step;
      if (next >= 0 && next < reports.length) {
        setState(() => _selected = reports[next].id);
      }
    }

    return SectionCard(
      children: [
        if (multiple)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                tooltip: context.tr('Previous problem'),
                onPressed: index == 0 ? null : () => move(-1),
                icon: const Icon(Icons.chevron_left),
              ),
              TrText('Problem ${index + 1} of ${reports.length}'),
              IconButton(
                tooltip: context.tr('Next problem'),
                onPressed: index == reports.length - 1 ? null : () => move(1),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: multiple ? (_) => _drag = 0 : null,
          onHorizontalDragUpdate: multiple
              ? (details) => _drag += details.primaryDelta ?? 0
              : null,
          onHorizontalDragEnd: multiple
              ? (details) {
                  final velocity = details.primaryVelocity ?? 0;
                  if (_drag.abs() >= 40) {
                    move(_drag < 0 ? 1 : -1);
                  } else if (velocity.abs() >= 250) {
                    move(velocity < 0 ? 1 : -1);
                  }
                }
              : null,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: Column(
              key: ValueKey(report.id),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InfoRow(
                  title: title,
                  trailingWidget: StatusBadge(
                    label: report.type == AlertType.spotMaintenance
                        ? 'Maintenance'
                        : report.severity.label,
                    tone: report.type == AlertType.spotMaintenance
                        ? BadgeTone.plain
                        : alertSeverityTone(report.severity),
                  ),
                ),
                if (report.reportReason case final reason?)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Column(
                      children: [
                        _ProblemField(label: 'Reason', value: reason),
                        _ProblemField(
                          label: 'Failure type',
                          value: report.failureType,
                        ),
                        _ProblemField(label: 'Note', value: report.reportNote),
                      ],
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: TrText(
                      report.description,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => widget.onOpen(report),
                    child: const TrText('View alert'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ProblemField extends StatelessWidget {
  const _ProblemField({required this.label, required this.value});

  final String label;
  final String? value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 96, child: TrText(label, style: theme.labelMedium)),
          Expanded(
            child: TrText(
              value?.isNotEmpty == true ? value! : '—',
              style: theme.bodyMedium,
              maxLines: label == 'Note' ? 2 : 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _OccupancyScreenState extends State<OccupancyScreen> {
  final _searchController = TextEditingController();
  final _filters = <SpotFilter>{};
  String _query = '';
  String? _visibleFloor;
  double _floorDrag = 0;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool _matches(ParkingSpot spot) {
    if (_query.isNotEmpty &&
        !spot.code.toLowerCase().contains(_query.toLowerCase())) {
      return false;
    }
    return _filters.every(
      (filter) => switch (filter) {
        SpotFilter.available => spot.availability == SpotAvailability.available,
        SpotFilter.issues =>
          spot.hasIssue ||
              spot.availability == SpotAvailability.unavailable ||
              spot.availability == SpotAvailability.maintenance,
        SpotFilter.standard => spot.labels.contains(SpotType.standard),
        SpotFilter.ev => spot.labels.contains(SpotType.ev),
        SpotFilter.covered => spot.labels.contains(SpotType.covered),
        SpotFilter.accessible => spot.labels.contains(SpotType.accessible),
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final admin = AdminScope.of(context);
    final zones = [...admin.zones]
      ..sort((a, b) {
        final order = (a.createdAt?.microsecondsSinceEpoch ?? 0).compareTo(
          b.createdAt?.microsecondsSinceEpoch ?? 0,
        );
        return order == 0 ? a.id.compareTo(b.id) : order;
      });
    final scopeSpots = admin.spots;
    final occupied = ParkingRules.physicallyOccupied(scopeSpots);
    final available = scopeSpots
        .where((s) => s.availability == SpotAvailability.available)
        .length;
    final unassigned = admin.spots
        .where((s) => admin.zoneById(s.zoneId) == null)
        .toList();
    final groups =
        <({String? zoneId, String title, List<ParkingSpot> spots, int total})>[
          for (final zone in zones)
            (
              zoneId: zone.id,
              title: zone.name,
              spots: admin.spotsOfZone(zone.id).where(_matches).toList(),
              total: zone.totalSpots,
            ),
        ].where((g) => g.spots.isNotEmpty).toList();
    final unassignedMatches = unassigned.where(_matches).toList();
    final updatedAt = admin.snapshot?.updatedAt ?? admin.now;
    final selectedIndex = groups.indexWhere(
      (group) => (group.zoneId ?? group.title) == _visibleFloor,
    );
    final floorIndex = selectedIndex < 0 ? 0 : selectedIndex;
    final floor = groups.isEmpty ? null : groups[floorIndex];
    final multipleFloors = groups.length > 1;
    void moveFloor(int offset) {
      final next = floorIndex + offset;
      if (next < 0 || next >= groups.length) return;
      final group = groups[next];
      setState(() => _visibleFloor = group.zoneId ?? group.title);
    }

    final liveParking = admin.liveParking;
    return RefreshIndicator(
      onRefresh: () async {
        liveParking?.invalidateOccupancyPlans();
        await admin.refresh();
      },
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: PageContainer(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ScreenHeader(
                title: 'Live occupancy',
                subtitle: '${admin.facilityName} · real-time spot status',
                onProfileTap: () => showAccountSheet(context),
              ),
              TextField(
                key: const Key('spot-search'),
                controller: _searchController,
                onChanged: (value) => setState(() => _query = value.trim()),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hint: TrText('Search parking spot'),
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: context.tr('Clear search'),
                          icon: const Icon(Icons.close),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                        ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(28),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(28),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const SpotLegend(),
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: TrText(
                  'Filter spots',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (filter, label) in const [
                      (SpotFilter.available, 'Available'),
                      (SpotFilter.issues, 'Issues'),
                      (SpotFilter.standard, 'STD'),
                      (SpotFilter.ev, 'EV'),
                      (SpotFilter.covered, 'Covered'),
                      (SpotFilter.accessible, 'ACC'),
                    ])
                      SelectableChip(
                        label: label,
                        selected: _filters.contains(filter),
                        onTap: () => setState(() {
                          if (!_filters.remove(filter)) {
                            if (filter == SpotFilter.standard) {
                              _filters.removeAll({
                                SpotFilter.ev,
                                SpotFilter.covered,
                                SpotFilter.accessible,
                              });
                            } else if (filter == SpotFilter.ev ||
                                filter == SpotFilter.covered ||
                                filter == SpotFilter.accessible) {
                              _filters.remove(SpotFilter.standard);
                            }
                            _filters.add(filter);
                          }
                        }),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (floor == null && unassignedMatches.isEmpty)
                const Card(
                  child: EmptyView(
                    icon: Icons.search_off,
                    title: 'No spots match the filters',
                    message: 'Change the filter or search another code.',
                  ),
                )
              else if (floor != null) ...[
                if (multipleFloors)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        tooltip: context.tr('Previous floor'),
                        onPressed: floorIndex == 0 ? null : () => moveFloor(-1),
                        icon: const Icon(Icons.chevron_left),
                      ),
                      TrText('Floor ${floorIndex + 1} of ${groups.length}'),
                      IconButton(
                        tooltip: context.tr('Next floor'),
                        onPressed: floorIndex == groups.length - 1
                            ? null
                            : () => moveFloor(1),
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: multipleFloors
                      ? (_) => _floorDrag = 0
                      : null,
                  onHorizontalDragUpdate: multipleFloors
                      ? (details) {
                          _floorDrag += details.primaryDelta ?? 0;
                        }
                      : null,
                  onHorizontalDragEnd: multipleFloors
                      ? (details) {
                          final velocity = details.primaryVelocity ?? 0;
                          if (_floorDrag.abs() >= 40) {
                            moveFloor(_floorDrag < 0 ? 1 : -1);
                          } else if (velocity.abs() >= 250) {
                            moveFloor(velocity < 0 ? 1 : -1);
                          }
                        }
                      : null,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    child: FutureBuilder<FloorPlanPreview?>(
                      key: ValueKey(floor.zoneId ?? floor.title),
                      future: floor.zoneId == null
                          ? null
                          : liveParking?.occupancyFloorPlan(floor.zoneId!),
                      builder: (context, snapshot) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (snapshot.hasError ||
                              snapshot.data?.imageError != null)
                            const NoticeCard(
                              message: 'Could not load the floor plan. Pull down to retry.',
                            ),
                          ZoneSpotsCard(
                            title: floor.title,
                            totalSpots: floor.total,
                            spots: floor.spots,
                            plan: snapshot.data,
                            loadingPlan:
                                snapshot.connectionState ==
                                ConnectionState.waiting,
                            allowInlineZoom: !multipleFloors,
                            onExpand: floor.zoneId == null
                                ? null
                                : () => pushAdminPage<void>(
                                    context,
                                    _ZoneOccupancyDetails(
                                      zoneId: floor.zoneId!,
                                    ),
                                  ),
                            showLane: _filters.isEmpty && _query.isEmpty,
                            onSpotTap: (spot) => showSpotDetails(context, spot),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (unassignedMatches.isNotEmpty) ...[
                ZoneSpotsCard(
                  title: 'Unassigned spots',
                  totalSpots: unassigned.length,
                  spots: unassignedMatches,
                  onSpotTap: (spot) => showSpotDetails(context, spot),
                ),
                const SizedBox(height: 12),
              ],
              _LiveSummaryCard(
                title: '${admin.facilityName} · All zones',
                occupied: occupied,
                total: scopeSpots.length,
                available: available,
                updatedAt: updatedAt,
                stale: admin.error != null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LiveSummaryCard extends StatelessWidget {
  const _LiveSummaryCard({
    required this.title,
    required this.occupied,
    required this.total,
    required this.available,
    required this.updatedAt,
    required this.stale,
  });

  final String title;
  final int occupied;
  final int total;
  final int available;
  final DateTime updatedAt;
  final bool stale;

  @override
  Widget build(BuildContext context) {
    Widget figure(String value, String label, Color color) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TrText(
          value,
          style: TextStyle(
            color: color,
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        TrText(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: TrText(
                    title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                StatusBadge(
                  label: stale ? 'Delayed' : 'Live',
                  tone: stale ? BadgeTone.warning : BadgeTone.success,
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: figure(
                    '$occupied / $total',
                    'occupied',
                    AppColors.primary,
                  ),
                ),
                Expanded(
                  child: figure('$available', 'available', AppColors.success),
                ),
                Expanded(
                  child: figure(
                    Formatters.time(updatedAt),
                    'last update',
                    AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Bottom sheet with the independent occupancy, reservation and sensor states.
enum _ZoneDetailFilter { all, available, occupied, issues }

class _ZoneOccupancyDetails extends StatefulWidget {
  const _ZoneOccupancyDetails({required this.zoneId});

  final String zoneId;

  @override
  State<_ZoneOccupancyDetails> createState() => _ZoneOccupancyDetailsState();
}

class _ZoneOccupancyDetailsState extends State<_ZoneOccupancyDetails> {
  _ZoneDetailFilter _filter = _ZoneDetailFilter.all;

  @override
  Widget build(BuildContext context) {
    final admin = AdminScope.of(context);
    final zone = admin.zoneById(widget.zoneId);
    final spots = admin.spotsOfZone(widget.zoneId)
      ..sort((a, b) => a.code.compareTo(b.code));
    final visible = spots
        .where(
          (spot) => switch (_filter) {
            _ZoneDetailFilter.all => true,
            _ZoneDetailFilter.available =>
              spot.availability == SpotAvailability.available,
            _ZoneDetailFilter.occupied =>
              spot.availability == SpotAvailability.occupied,
            _ZoneDetailFilter.issues =>
              spot.hasIssue ||
                  spot.availability == SpotAvailability.unavailable ||
                  spot.availability == SpotAvailability.maintenance,
          },
        )
        .toList();
    final lastUpdate = admin.snapshot?.updatedAt;
    final theme = Theme.of(context);
    const metrics = [
      (SpotAvailability.occupied, AppColors.textPrimary),
      (SpotAvailability.available, AppColors.success),
      (SpotAvailability.reserved, AppColors.spotReserved),
      (SpotAvailability.unavailable, AppColors.danger),
    ];

    return Scaffold(
      appBar: AppBar(title: const TrText('Zone occupancy')),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: admin.refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              TrText(admin.facilityName, style: theme.textTheme.headlineSmall),
              const SizedBox(height: 4),
              TrText(
                [
                  zone?.name ?? 'Zone',
                  if (lastUpdate != null)
                    'Updated ${Formatters.relative(lastUpdate, admin.now)}',
                ].join(' · '),
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (status, color) in metrics)
                    Expanded(
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 10,
                          ),
                          child: Column(
                            children: [
                              TrText(
                                '${spots.where((spot) => spot.availability == status).length}',
                                style: theme.textTheme.titleLarge?.copyWith(
                                  color: color,
                                ),
                              ),
                              const SizedBox(height: 4),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: TrText(
                                  status.label,
                                  style: theme.textTheme.bodySmall,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              const NoticeCard(
                message: 'Tap a spot to see occupancy, reservation, guest session and sensor health.',
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                children: [
                  for (final filter in _ZoneDetailFilter.values)
                    ChoiceChip(
                      label: TrText(switch (filter) {
                        _ZoneDetailFilter.all => 'All',
                        _ZoneDetailFilter.available => 'Available',
                        _ZoneDetailFilter.occupied => 'Occupied',
                        _ZoneDetailFilter.issues => 'Issues',
                      }),
                      selected: _filter == filter,
                      onSelected: (_) => setState(() => _filter = filter),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (visible.isEmpty)
                const Card(
                  child: EmptyView(
                    icon: Icons.search_off,
                    title: 'No matching spots',
                    message: 'Try another filter.',
                  ),
                )
              else
                SectionCard(
                  children: [
                    for (final spot in visible)
                      InfoRow(
                        title: '${spot.code} · ${spot.availability.label}',
                        subtitle:
                            '${spot.guestSessionId == null ? spot.reservation.label : 'Guest session'} · Sensor ${spot.sensorHealth.label.toLowerCase()}',
                        trailingWidget: StatusBadge(
                          label: spot.hasUnvalidatedOccupancy
                              ? 'Issue'
                              : spot.availability.label,
                          tone: availabilityTone(spot),
                        ),
                        onTap: () => showSpotDetails(context, spot),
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

Future<void> showSpotDetails(
  BuildContext context,
  ParkingSpot initialSpot, {
  EmployeeAssignment? scheduledAssignment,
}) {
  final admin = AdminScope.of(context);
  final detailsByReservation = <String, Future<Map<String, dynamic>>>{};

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => ListenableBuilder(
      listenable: admin,
      builder: (_, _) {
        final spot = admin.spotById(initialSpot.id) ?? initialSpot;
        final employees =
            admin.spotById(initialSpot.id) == null &&
                scheduledAssignment != null
            ? [scheduledAssignment]
            : spot.employeeAssignments;
        final zone = admin.zoneById(spot.zoneId);
        final allowsStaff = zone?.allowsStaffAssignments == true;
        final session = spot.guestSessionId == null
            ? null
            : admin.sessionById(spot.guestSessionId!);
        final repository = admin.liveParking;
        final problems = admin.pendingAlerts
            .where((alert) => alert.spotId == spot.id)
            .toList();
        final maintenance = admin.pendingAlerts
            .where(
              (alert) =>
                  alert.type == AlertType.spotMaintenance &&
                  alert.spotId == spot.id,
            )
            .firstOrNull;
        final reservationId = spot.reservationCode;
        final reservation =
            session != null || reservationId == null || repository == null
            ? null
            : detailsByReservation.putIfAbsent(
                reservationId,
                () => repository.reservationOperatorDetails(reservationId),
              );
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TrText(
                        'Spot ${spot.code}',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    StatusBadge(
                      label: spot.hasUnvalidatedOccupancy
                          ? 'Unvalidated'
                          : spot.availability.label,
                      tone: availabilityTone(spot),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                TrText(
                  zone?.name ?? 'Unassigned',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 16),
                for (final employee in employees) ...[
                  SectionCard(
                    children: [
                      InfoRow(
                        title: 'Employee assignment',
                        trailingWidget:
                            spot.employeeAssignment?.id == employee.id
                            ? const StatusBadge(
                                label: 'Employee reserved',
                                tone: BadgeTone.employee,
                              )
                            : null,
                      ),
                      InfoRow(title: 'Employee', subtitle: employee.employee),
                      InfoRow(
                        title: 'Days',
                        subtitle: employee.days
                            .map(
                              (day) => context.tr(
                                EmployeeAssignment.dayNames[day - 1],
                              ),
                            )
                            .join(', '),
                      ),
                      InfoRow(
                        title: 'Hours',
                        subtitle: employeeAssignmentHours(context, employee),
                      ),
                      if (repository != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (allowsStaff) ...[
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor:
                                        BadgeTone.employee.foreground,
                                  ),
                                  icon: const Icon(
                                    Icons.edit_calendar_outlined,
                                  ),
                                  label: const TrText(
                                    'Edit employee assignment',
                                  ),
                                  onPressed: () {
                                    pushAdminPage<void>(
                                      context,
                                      AssignEmployeeSpotScreen(
                                        spot: spot,
                                        assignment: employee,
                                      ),
                                    );
                                  },
                                ),
                                const SizedBox(height: 8),
                              ],
                              OutlinedButton.icon(
                                icon: const Icon(Icons.event_busy_outlined),
                                label: const TrText('Release spot'),
                                onPressed: () async {
                                  final confirmed = await showDialog<bool>(
                                    context: sheetContext,
                                    builder: (dialog) => AlertDialog(
                                      title: const TrText('Remove assignment?'),
                                      content: const TrText(
                                        'Remove this employee schedule from the spot?',
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () =>
                                              Navigator.pop(dialog),
                                          child: const TrText('Cancel'),
                                        ),
                                        FilledButton(
                                          onPressed: () =>
                                              Navigator.pop(dialog, true),
                                          child: const TrText('Release spot'),
                                        ),
                                      ],
                                    ),
                                  );
                                  if (confirmed != true ||
                                      !sheetContext.mounted) {
                                    return;
                                  }
                                  try {
                                    await admin.releaseEmployeeSpot(employee);
                                  } catch (_) {
                                    if (sheetContext.mounted) {
                                      ScaffoldMessenger.of(
                                        sheetContext,
                                      ).showSnackBar(
                                        const SnackBar(
                                          content: TrText(
                                            'Could not remove the assignment.',
                                          ),
                                        ),
                                      );
                                    }
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
                if (session != null)
                  SectionCard(
                    children: [
                      const InfoRow(
                        title: 'Guest session',
                        trailingWidget: StatusBadge(
                          label: 'Occupied',
                          tone: BadgeTone.info,
                        ),
                      ),
                      InfoRow(title: 'Plate', trailing: session.plate),
                      InfoRow(
                        title: 'Entry',
                        trailing: Formatters.dayAndTime(
                          session.entryAt,
                          admin.now,
                        ),
                      ),
                      InfoRow(
                        title: 'Payment at exit',
                        trailing: session.paymentMethod?.label,
                      ),
                    ],
                  )
                else if (reservationId != null)
                  FutureBuilder(
                    key: ValueKey(reservationId),
                    future: reservation,
                    builder: (context, snapshot) {
                      final details = snapshot.data;
                      final start =
                          spot.reservationStartAt ??
                          DateTime.tryParse('${details?['startAt']}');
                      final end =
                          spot.reservationEndAt ??
                          DateTime.tryParse('${details?['endAt']}');
                      final occupied =
                          spot.availability == SpotAvailability.occupied;
                      return SectionCard(
                        children: [
                          InfoRow(
                            title: 'Reservation',
                            trailingWidget: StatusBadge(
                              label: occupied ? 'Occupied' : 'Reserved',
                              tone: occupied
                                  ? BadgeTone.info
                                  : BadgeTone.warning,
                            ),
                          ),
                          if (details != null) ...[
                            InfoRow(
                              title: 'Name',
                              subtitle: details['driverName'] as String?,
                            ),
                            InfoRow(
                              title: 'Plate',
                              trailing: details['plate'] as String?,
                            ),
                          ] else if (snapshot.hasError)
                            const InfoRow(
                              title: 'Could not load driver details. Reopen to retry.',
                            )
                          else if (reservation != null)
                            const InfoRow(title: 'Loading driver details…'),
                          if (start != null)
                            InfoRow(
                              title: 'Start time',
                              trailing: Formatters.dayAndTime(start, admin.now),
                            ),
                          if (end != null)
                            InfoRow(
                              title: 'End time',
                              trailing: Formatters.dayAndTime(end, admin.now),
                            ),
                        ],
                      );
                    },
                  ),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final label in spot.labels)
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: AppColors.surfaceAlt,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          child: TrText(
                            label == SpotType.ev
                                ? 'Electric charging'
                                : label.label,
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                SpotStateTable(spot: spot),
                const SizedBox(height: 12),
                if (problems.isNotEmpty) ...[
                  _SpotProblemCarousel(
                    reports: problems,
                    onOpen: (alert) {
                      Navigator.of(sheetContext).pop();
                      pushAdminPage<void>(
                        context,
                        AlertDetailScreen(alertId: alert.id),
                      );
                    },
                  ),
                  const SizedBox(height: 12),
                ],
                if (spot.availability == SpotAvailability.inactive)
                  const SpotNotice(
                    'This spot is registered but has not been enabled for booking.',
                  )
                else if (spot.availability == SpotAvailability.maintenance) ...[
                  if (maintenance?.assignedWorker case final worker?)
                    InfoRow(title: 'Assigned worker', subtitle: worker),
                  if (maintenance != null)
                    OutlinedButton(
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        pushAdminPage<void>(
                          context,
                          AlertDetailScreen(alertId: maintenance.id),
                        );
                      },
                      child: const TrText('Resolve maintenance'),
                    ),
                ] else if (spot.availability == SpotAvailability.unavailable &&
                    spot.unavailableReason != 'OPEN_PROBLEM_REPORT')
                  SpotNotice(switch (spot.unavailableReason) {
                    'OUT_OF_SERVICE' =>
                      'Out of service. Booking and guest entry are blocked.',
                    'FACILITY_INACTIVE' => 'The parking facility is inactive.',
                    'ZONE_INACTIVE' => 'The floor or zone is inactive.',
                    'NO_ACTIVE_SENSOR' =>
                      'No active sensor is assigned to this spot.',
                    'TENANT_SUBSCRIPTION_NOT_ACTIVE' =>
                      'The parking subscription is inactive.',
                    'SENSOR_HEALTH' => 'The sensor has an unresolved health issue. Check sensor alerts.',
                    'NO_READING' =>
                      'The sensor has not sent its first reading.',
                    'STALE_READING' =>
                      'The last sensor reading is out of date.',
                    'LOW_QUALITY' =>
                      'The last sensor reading is below the required quality.',
                    _ when !spot.hasSensor =>
                      'No active sensor is assigned to this spot.',
                    _ => 'There is no reliable sensor reading for this spot.',
                  })
                else if (spot.hasUnvalidatedOccupancy)
                  const SpotNotice(
                    'Occupied without a registered entry. Review the occupancy alert.',
                  ),
                if (spot.canStartGuestSession && (zone?.isActive ?? false)) ...[
                  const SizedBox(height: 12),
                  FilledButton(
                    key: const Key('spot-start-guest'),
                    onPressed: () {
                      Navigator.of(sheetContext).pop();
                      pushAdminPage<void>(
                        context,
                        NewGuestSessionScreen(initialSpotId: spot.id),
                      );
                    },
                    child: const TrText('Start guest session here'),
                  ),
                ],
                if (repository != null &&
                    spot.availability != SpotAvailability.maintenance) ...[
                  const SizedBox(height: 16),
                  if (spot.canStartGuestSession && allowsStaff) ...[
                    OutlinedButton.icon(
                      icon: const Icon(Icons.badge_outlined),
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        pushAdminPage<void>(
                          context,
                          AssignEmployeeSpotScreen(spot: spot),
                        );
                      },
                      label: const TrText('Assign spot to employee'),
                    ),
                    const SizedBox(height: 12),
                  ],
                  OutlinedButton.icon(
                    icon: const Icon(Icons.report_problem_outlined),
                    onPressed: () {
                      Navigator.of(sheetContext).pop();
                      pushAdminPage<void>(
                        context,
                        SpotReportScreen(spot: spot),
                      );
                    },
                    label: const TrText('Report problem'),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    ),
  );
}
