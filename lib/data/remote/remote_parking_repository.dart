import 'dart:convert';
import 'dart:typed_data';

import '../../domain/parking_rules.dart';
import '../../core/utils/evidence_image.dart';
import '../models/guest_session.dart';
import '../models/monitoring.dart'
    as monitoring
    show ResolutionClassification, SensorHealthEvent;
import '../models/operational_alert.dart';
import '../models/parking_snapshot.dart';
import '../models/parking_spot.dart';
import '../models/employee_assignment.dart';
import '../models/parking_zone.dart';
import '../repositories/parking_repository.dart';
import 'spotgo_api.dart';

class RemoteParkingRepository implements ParkingRepository {
  RemoteParkingRepository(this.api);
  final SpotGoApi api;

  static const _sensorHealthCacheDuration = Duration(seconds: 5);
  final _sensorHealthCache = <String, _SpotSensorHealth>{};
  DateTime? _sensorHealthSyncedAt;
  final _zones = <String, Json>{};
  final _spots = <String, ParkingSpot>{};
  final _guests = <String, GuestSession>{};
  final _alerts = <String, OperationalAlert>{};
  final _occupancyPlans = <String, Future<FloorPlanPreview?>>{};

  Future<FloorPlanPreview?> occupancyFloorPlan(String zoneId) => _occupancyPlans
      .putIfAbsent(zoneId, () => currentFloorPlan(zoneId, includeImage: false));

  void invalidateOccupancyPlans() => _occupancyPlans.clear();

  Json get _tenant =>
      api.tenant ??
      (throw const ParkingRuleException(
        'Your session has ended. Sign in again.',
      ));

  Future<
    ({
      String address,
      String district,
      int opens,
      int closes,
      double price,
      int minutes,
    })
  >
  parkingConfiguration() async {
    api.tenant = await api.object('/tenants/${_tenant['tenantId']}');
    return currentParkingConfiguration;
  }

  ({
    String address,
    String district,
    int opens,
    int closes,
    double price,
    int minutes,
  })
  get currentParkingConfiguration {
    final tenant = _tenant;
    final rules = _json(tenant['rules']);
    final tariff = _json(rules['tariff_rules']);
    final hours = _json(rules['operating_hours']);
    return (
      address: tenant['address'] as String,
      district: rules['district'] as String? ?? _district(tenant['address']),
      opens: hours['opens_at_minutes'] as int? ?? 0,
      closes: hours['closes_at_minutes'] as int? ?? 1439,
      price: (tariff['price_per_period'] as num).toDouble(),
      minutes: (tariff['period_minutes'] as num).toInt(),
    );
  }

  Future<void> saveParkingConfiguration({
    required String address,
    required String district,
    required int opens,
    required int closes,
    required double price,
    required int minutes,
  }) async {
    final path = '/tenants/${_tenant['tenantId']}';
    final tenant = await api.object(path);
    final rules = _json(tenant['rules']);
    await _updateTenant(path, tenant, address, {
      ...rules,
      'district': district,
      'operating_hours': {
        'opens_at_minutes': opens,
        'closes_at_minutes': closes,
      },
      'tariff_rules': {
        ..._json(rules['tariff_rules']),
        'period_minutes': minutes,
        'price_per_period': price,
        'rounding': 'PRORATED',
      },
    });
  }

  List<String> get parkingRules =>
      (_json(_tenant['rules'])['coexistence_rules'] as List? ?? const [])
          .whereType<String>()
          .toList();

  Future<void> saveParkingRules(List<String> entries) async {
    final path = '/tenants/${_tenant['tenantId']}';
    final tenant = await api.object(path);
    await _updateTenant(path, tenant, tenant['address'] as String, {
      ..._json(tenant['rules']),
      'coexistence_rules': entries,
    });
  }

  Future<void> _updateTenant(
    String path,
    Json tenant,
    String address,
    Json rules,
  ) async {
    api.tenant = await api.object(
      path,
      method: 'PUT',
      body: {
        'name': tenant['name'],
        'address': address,
        'coordinates': tenant['coordinates'],
        'contactData': tenant['contactData'],
        'status': tenant['status'],
        'rules': rules,
      },
    );
  }

  Future<FloorPlanPreview?> currentFloorPlan(
    String zoneId, {
    bool includeImage = true,
  }) async {
    final json = await api.request(
      '/floor-plans/current',
      query: {'zoneId': zoneId},
    ) as Json?;
    if (json == null) return null;
    Uint8List? image;
    String? imageError;
    if (includeImage && json['hasImage'] == true) {
      try {
        final reference = json['fileReference'] as String;
        if (!RegExp(r'^/api/v1/floor-plans/[a-f0-9-]+/image$')
            .hasMatch(reference)) {
          throw const ParkingRuleException(
            'Unexpected floor plan image reference.',
          );
        }
        image = await api.request(
          reference.substring('/api/v1'.length),
        ) as Uint8List;
      } catch (_) {
        imageError = 'Could not load the published image. Reload the floor plan to try again.';
      }
    }
    return FloorPlanPreview(
      version: json['version'] as int,
      image: image,
      imageError: imageError,
      spots: (json['elements'] as List)
          .whereType<Json>()
          .where((element) => element['type'] == 'SPOT')
          .map(FloorPlanSpot.fromJson)
          .whereType<FloorPlanSpot>()
          .toList(),
    );
  }

  Future<List<FloorPlanSpot>> analyzeFloorPlan(Uint8List image) async {
    final result = await api.object(
      '/floor-plans/preview',
      method: 'POST',
      body: {'image': base64Encode(image)},
    );
    return (result['spots'] as List)
        .cast<Json>()
        .map(FloorPlanSpot.fromJson)
        .whereType<FloorPlanSpot>()
        .toList();
  }

  Future<void> updatePublishedSpotTypes(
    String zoneId,
    int version,
    Map<String, Set<SpotType>> types,
  ) async {
    await api.request(
      '/floor-plans/zones/$zoneId/spot-types',
      method: 'PUT',
      body: {
        'expectedVersion': version,
        'spotTypes': {
          for (final entry in types.entries)
            entry.key: entry.value
                .map((type) => type.name.toUpperCase())
                .toList(),
        },
      },
    );
  }

  Future<FloorPlanPublication> publishFloorPlan({
    required Uint8List image,
    required int expectedVersion,
    Map<String, Set<SpotType>> spotTypes = const {},
    String? zoneId,
    ParkingZone? draft,
  }) async {
    final result = await api.object(
      '/floor-plans/publish-image',
      method: 'POST',
      body: {
        'expectedVersion': expectedVersion,
        'image': base64Encode(image),
        'zoneId': ?zoneId,
        if (spotTypes.isNotEmpty)
          'spotTypes': {
            for (final entry in spotTypes.entries)
              entry.key: entry.value
                  .map((type) => type.name.toUpperCase())
                  .toList(),
          },
        if (draft != null) 'newZone': _zoneBody(draft, null),
      },
    );
    final publishedZoneId = result['zoneId'] as String;
    _occupancyPlans.remove(publishedZoneId);
    return FloorPlanPublication(
      zoneId: publishedZoneId,
      version: result['version'] as int,
      billingStatus: (result['billing'] as Json?)?['status'] as String?,
    );
  }

  Json _zoneBody(ParkingZone zone, Json? existing) => {
    'name': zone.name,
    'location': {..._json(existing?['location'])},
    'colorCode': existing?['colorCode'] ?? '#2563EB',
    'status': zone.isActive ? 'ACTIVE' : 'INACTIVE',
    'allowedProfileTypes': [
      if (zone.authorizedProfiles.contains(AccessProfile.standard)) 'PRIVATE',
      if (zone.authorizedProfiles.contains(AccessProfile.tenantStaff))
        'EMPLOYEE',
      if (zone.authorizedProfiles.contains(AccessProfile.taxi)) 'TAXI',
    ],
  };

  @override
  Future<ParkingSnapshot> fetchSnapshot() async {
    final tenant = _tenant;
    final groups = await Future.wait([
      api.list('/parking-zones'),
      api.list('/guest-parking-sessions'),
      api.list('/reservations'),
      api.list('/occupancy-sensors'),
      api.list('/occupancy-alerts'),
      api.list('/capacity-alerts'),
      api.list('/occupancy-conflicts'),
      api.list('/outstanding-balances'),
      api.list('/spot-operations/reports'),
      api.list('/spot-operations/staff-assignments'),
    ]);
    final employeeAssignments = <String, List<EmployeeAssignment>>{};
    for (final assignment in groups[9].map(_employeeAssignment)) {
      (employeeAssignments[assignment.spotId] ??= []).add(assignment);
    }
    final now = DateTime.now().toUtc();
    final zoneRows = groups[0];
    final guestRows = groups[1];
    final reservations = groups[2];
    final conflicts = _index(groups[6], 'conflictId');
    final openGuests = _index(
      guestRows.where((row) => row['status'] == 'OPEN'),
      'spotId',
    );
    final activeReservations = _index(
      reservations.where((row) => row['status'] == 'ACTIVE'),
      'spotId',
    );
    final currentReservations = _index(
      reservations.where((row) {
        final start = _date(row['startAt']);
        final end = _date(row['endAt']);
        return row['status'] == 'RESERVED' &&
            start != null &&
            start.isBefore(now.add(const Duration(minutes: 1))) &&
            end != null &&
            end.isAfter(now);
      }),
      'spotId',
    );
    final confirmed = reservations
        .where(
          (row) => row['status'] == 'RESERVED' || row['status'] == 'ACTIVE',
        )
        .toList();
    final confirmedById = _index(confirmed, 'reservationId');
    final extensions = _index(confirmed, 'parentReservationId');

    final spotRowsByZone = <String, List<Json>>{};
    final availabilityByZone = <String, Map<String, Json>>{};
    await Future.wait(
      zoneRows.map((zone) async {
        final zoneId = zone['zoneId'] as String;
        final results = await Future.wait([
          api.list('/parking-spots', {'zoneId': zoneId}),
          api.list('/parking-spots/availability', {
            'zoneId': zoneId,
            'startAt': now.toIso8601String(),
            'endAt': now.add(const Duration(hours: 1)).toIso8601String(),
          }),
        ]);
        spotRowsByZone[zoneId] = results[0];
        availabilityByZone[zoneId] = _index(results[1], 'spotId');
      }),
    );
    final spotRows = spotRowsByZone.values.expand((rows) => rows).toList();
    final sensorsBySpot = <String, Json>{};
    for (final sensor in groups[3]) {
      if (sensor['status'] == 'ACTIVE' && sensor['spotId'] is String) {
        sensorsBySpot[sensor['spotId'] as String] = sensor;
      }
    }
    final sensorHealth = await _loadSensorHealth(spotRows, sensorsBySpot, now);

    final loadedSpots = <ParkingSpot>[];
    for (final zone in zoneRows) {
      final zoneId = zone['zoneId'] as String;
      final availability = availabilityByZone[zoneId] ?? const <String, Json>{};
      loadedSpots.addAll(
        (spotRowsByZone[zoneId] ?? const <Json>[]).map((row) {
          final id = row['spotId'] as String;
          final state = availability[id];
          final sensor = sensorsBySpot[id];
          final sensorState =
              sensorHealth[id] ??
              const _SpotSensorHealth(
                health: SensorHealth.failed,
                reason: '',
                sensorId: null,
              );
          final occupancy = switch (state?['physicalOccupancy']) {
            'AVAILABLE' => OccupancyStatus.available,
            'OCCUPIED' => OccupancyStatus.occupied,
            'UNAVAILABLE' => OccupancyStatus.unavailable,
            _ => OccupancyStatus.unknown,
          };
          final reservation = activeReservations[id] ?? currentReservations[id];
          var root = reservation;
          for (
            var parent = confirmedById[root?['parentReservationId']];
            parent != null;
            parent = confirmedById[parent['parentReservationId']]
          ) {
            root = parent;
          }
          var tail = reservation;
          for (
            var extension = extensions[tail?['reservationId']];
            extension != null;
            extension = extensions[extension['reservationId']]
          ) {
            tail = extension;
          }
          return ParkingSpot(
            id: id,
            code: row['code'] as String,
            employeeAssignments: employeeAssignments[id] ?? const [],
            zoneId: zoneId,
            type: _spotType(row),
            hasEvCharger: _json(row['features'])['ev_charger'] == true,
            hasCover: _json(row['features'])['covered'] == true,
            isAccessible: _json(row['features'])['accessible'] == true,
            occupancy: occupancy,
            operationalStatus: switch (row['operationalStatus']) {
              'INACTIVE' => SpotOperationalStatus.inactive,
              'MAINTENANCE' => SpotOperationalStatus.maintenance,
              'ACTIVE'
                  when zone['status'] == 'ACTIVE' &&
                      tenant['status'] == 'ACTIVE' =>
                SpotOperationalStatus.active,
              _ => SpotOperationalStatus.unavailable,
            },
            unavailableReason: switch (row['operationalStatus']) {
              'UNAVAILABLE' => 'OUT_OF_SERVICE',
              _ when tenant['status'] != 'ACTIVE' => 'FACILITY_INACTIVE',
              _ when zone['status'] != 'ACTIVE' => 'ZONE_INACTIVE',
              _ when state?['reason'] == 'OPEN_PROBLEM_REPORT' =>
                'OPEN_PROBLEM_REPORT',
              _ => state?['physicalUnavailableReason'] as String?,
            },
            reservation: activeReservations.containsKey(id)
                ? ReservationState.active
                : reservation != null
                ? ReservationState.reserved
                : ReservationState.none,
            reservationCode: root?['reservationId'] as String?,
            reservationStartAt: _date(root?['startAt']),
            reservationEndAt: _date(tail?['endAt']),
            sensorId: sensor?['sensorId'] as String? ?? '',
            sensorHealth: sensorState.health,
            sensorHealthReason: sensorState.reason,
            lastReadingAt:
                _date(sensor?['lastSeenAt']) ??
                DateTime.fromMillisecondsSinceEpoch(0),
            bookable: state?['bookable'] == true,
            availabilityReason: state?['reason'] as String? ?? '',
            guestSessionId: openGuests[id]?['guestSessionId'] as String?,
          );
        }),
      );
    }
    if (!identical(tenant, api.tenant)) {
      throw const ParkingRuleException(
        'Your session has ended. Sign in again.',
      );
    }
    final spots = loadedSpots;
    _spots
      ..clear()
      ..addEntries(spots.map((spot) => MapEntry(spot.id, spot)));
    _zones
      ..clear()
      ..addAll(_index(zoneRows, 'zoneId'));
    final zones = zoneRows.map((row) => _zone(row, tenant)).toList();
    final guests = guestRows.map(_guest).toList();
    final linkedAlerts = groups[8]
        .map((report) => report['occupancyAlertId'])
        .toSet();
    final alerts = [
      for (final row in groups[4])
        if (!linkedAlerts.contains(row['alertId']))
          _alert(row, conflict: conflicts[row['conflictId']]),
      for (final row in groups[5]) _alert(row, capacity: true),
      for (final row in groups[8]) _spotReport(row),
    ];
    _guests
      ..clear()
      ..addEntries(guests.map((item) => MapEntry(item.id, item)));
    _alerts
      ..clear()
      ..addEntries(alerts.map((item) => MapEntry(item.id, item)));
    return ParkingSnapshot(
      facilityName: tenant['name'] as String,
      district:
          _json(tenant['rules'])['district'] as String? ??
          _district(tenant['address']),
      zones: zones,
      spots: spots,
      alerts: alerts,
      guestSessions: guests,
      outstandingBalances: groups[7]
          .where((row) => row['status'] == 'OPEN')
          .length,
      audit: const [],
      updatedAt: DateTime.now(),
    );
  }

  Future<Map<String, _SpotSensorHealth>> _loadSensorHealth(
    List<Json> spots,
    Map<String, Json> sensorsBySpot,
    DateTime now,
  ) async {
    final cacheIsFresh =
        _sensorHealthSyncedAt != null &&
        now.difference(_sensorHealthSyncedAt!) < _sensorHealthCacheDuration &&
        spots.every((spot) {
          final spotId = spot['spotId'] as String;
          final sensorId = sensorsBySpot[spotId]?['sensorId'] as String?;
          return _sensorHealthCache[spotId]?.sensorId == sensorId;
        });
    if (cacheIsFresh) return Map.of(_sensorHealthCache);

    final sensorIds = sensorsBySpot.values
        .map((sensor) => sensor['sensorId'])
        .whereType<String>()
        .toSet();
    final eventResults = await Future.wait(
      sensorIds.map(
        (sensorId) async => (
          sensorId,
          await api.list('/sensor-health-events', {'sensorId': sensorId}),
        ),
      ),
    );
    final healthBySensor = <String, _SpotSensorHealth>{};
    for (final (sensorId, rows) in eventResults) {
      final currentEvents =
          rows
              .map(monitoring.SensorHealthEvent.fromJson)
              .where((event) => event.recoveredAt == null)
              .toList()
            ..sort(
              (a, b) => (b.observedAt ?? DateTime.fromMillisecondsSinceEpoch(0))
                  .compareTo(
                    a.observedAt ?? DateTime.fromMillisecondsSinceEpoch(0),
                  ),
            );
      if (currentEvents.isNotEmpty) {
        final event = currentEvents.first;
        healthBySensor[sensorId] = _SpotSensorHealth(
          health: switch (event.health.name) {
            'healthy' => SensorHealth.healthy,
            'degraded' => SensorHealth.degraded,
            'failed' => SensorHealth.failed,
            _ => SensorHealth.failed,
          },
          reason: event.reason,
          sensorId: sensorId,
        );
      }
    }

    final result = <String, _SpotSensorHealth>{};
    final withoutHealthEvent = <Json>[];
    for (final spot in spots) {
      final spotId = spot['spotId'] as String;
      final sensorId = sensorsBySpot[spotId]?['sensorId'] as String?;
      final health = sensorId == null ? null : healthBySensor[sensorId];
      if (health != null) {
        result[spotId] = health;
      } else {
        withoutHealthEvent.add(spot);
      }
    }

    final observations = await Future.wait(
      withoutHealthEvent.map((spot) async {
        final spotId = spot['spotId'] as String;
        return (
          spotId,
          await api.object('/occupancy-sensors/spots/$spotId/occupancy'),
        );
      }),
    );
    for (final (spotId, observation) in observations) {
      final reason = observation['reason'] as String? ?? '';
      result[spotId] = _SpotSensorHealth(
        health: reason == 'NO_ACTIVE_SENSOR'
            ? SensorHealth.notAssigned
            : SensorHealth.failed,
        reason: reason,
        sensorId: sensorsBySpot[spotId]?['sensorId'] as String?,
      );
    }

    _sensorHealthCache
      ..clear()
      ..addAll(result);
    _sensorHealthSyncedAt = now;
    return result;
  }

  @override
  Future<ParkingZone> saveZone(
    ParkingZone zone, {
    required String actor,
  }) async {
    final tenant = _tenant;
    final existing = _zones[zone.id];
    final body = _zoneBody(zone, existing);
    final row = existing == null
        ? await api.request('/parking-zones', method: 'POST', body: body)
              as Json
        : await api.object(
            '/parking-zones/${zone.id}',
            method: 'PUT',
            body: body,
          );
    return _zone(row, tenant);
  }

  Future<Json> reservationOperatorDetails(String reservationId) =>
      api.object('/reservations/$reservationId/operator-details');

  Future<List<Json>> spotWorkers() => api.list('/spot-operations/staff');

  Future<({List<AuditEntry> entries, bool hasMore})> auditHistory(
    int page,
  ) async {
    final data = await api.request(
      '/audit-entries/parking',
      query: {'page': '$page'},
    ) as Json;
    final entries = (data['entries'] as List).cast<Json>().map((item) {
      final details = _json(item['details'])
          .map((key, value) => MapEntry(key, value.toString()));
      final actor =
          details['actor_role'] ??
          (item['accountId'] == null ? 'SYSTEM' : 'ACCOUNT');
      return AuditEntry(
        at: DateTime.parse(item['occurredAt'] as String),
        actor: _auditWords(actor),
        action: _auditTitle(item['action'] as String),
        before: details['before'] ?? '',
        after: details['after'] ?? '',
        accountId: item['accountId'] as String?,
        source: item['source'] as String?,
        result: item['result'] as String?,
        details: details,
      );
    }).toList();
    return (entries: entries, hasMore: data['hasMore'] == true);
  }

  String _auditTitle(String action) {
    if (action.contains('/api/v1/')) {
      final parts = action.split(' ');
      final route = parts.last.replaceFirst('/api/v1/', '');
      final labels = route
          .split('/')
          .where((part) => !part.startsWith('{'))
          .toList();
      if (labels.firstOrNull == 'spot-operations') labels.removeAt(0);
      final verb = switch (parts.first) {
        'POST' => 'Save',
        'DELETE' => 'Remove',
        _ => 'Update',
      };
      return '$verb ${labels.join(' · ').replaceAll('-', ' ')}';
    }
    if (action.contains('.')) {
      return _auditWords(action.split('.').skip(1).join(' '));
    }
    return _auditWords(action);
  }

  String _auditWords(String value) {
    if (value.isEmpty) return value;
    final words = value.replaceAll('_', ' ').toLowerCase();
    return '${words[0].toUpperCase()}${words.substring(1)}';
  }

  Future<Json> addSpotWorker(String name, String role, {String? roleLabel}) =>
      api.object(
        '/spot-operations/staff',
        method: 'POST',
        body: {'name': name, 'role': role, 'roleLabel': ?roleLabel},
      );

  Future<Json> editSpotWorker(
    String id,
    String name,
    String role, {
    String? roleLabel,
  }) => api.object(
    '/spot-operations/staff/$id',
    method: 'PUT',
    body: {'name': name, 'role': role, 'roleLabel': ?roleLabel},
  );

  Future<List<EmployeeAssignment>> staffAssignments() async =>
      (await api.list('/spot-operations/staff-assignments'))
          .map(_employeeAssignment)
          .toList();

  Future<void> assignStaffSpot(Json body) async {
    await api.object(
      '/spot-operations/staff-assignments',
      method: 'POST',
      body: body,
    );
  }

  Future<void> removeStaffAssignment(String id) async {
    await api.request(
      '/spot-operations/staff-assignments/$id',
      method: 'DELETE',
    );
  }

  EmployeeAssignment _employeeAssignment(Json row) => EmployeeAssignment(
    id: row['id'] as String,
    spotId: row['spotId'] as String,
    spotCode: row['spotCode'] as String,
    zoneId: row['zoneId'] as String,
    employee: _json(row['worker'])['name'] as String,
    days: (row['days'] as List).cast<int>(),
    startMinute: row['startMinute'] as int,
    endMinute: row['endMinute'] as int,
    activeNow: row['activeNow'] == true,
  );

  Future<OperationalAlert> reportSpot(Json body) async => _spotReport(
    await api.object('/spot-operations/reports', method: 'POST', body: body),
  );

  Future<void> startSpotMaintenance(
    String reportId,
    String workerId, {
    bool automatic = false,
  }) async {
    final collection = automatic ? 'occupancy-alerts' : 'reports';
    await api.object(
      '/spot-operations/$collection/$reportId/maintenance',
      method: 'POST',
      body: {'workerId': workerId},
    );
  }

  OperationalAlert _spotReport(Json row) {
    final worker = _json(row['worker']);
    final created = _date(row['createdAt']) ?? DateTime.now();
    final closed = _date(row['closedAt']);
    final acknowledged = _date(row['acknowledgedAt']);
    final sourceCreated = _date(row['sourceAlertCreatedAt']);
    final reviewed = sourceCreated == null
        ? acknowledged
        : _date(row['sourceAlertAcknowledgedAt']);
    final maintenance = row['kind'] == 'MAINTENANCE'
        ? _date(row['maintenanceStartedAt']) ?? acknowledged ?? created
        : null;
    final workerName = worker['name'] as String?;
    final reasonCode = row['reason'] as String;
    final reason =
        row['subject'] as String? ??
        '${reasonCode[0]}${reasonCode.substring(1).toLowerCase().replaceAll('_', ' ')}';
    return OperationalAlert(
      id: row['id'] as String,
      type: row['kind'] == 'MAINTENANCE'
          ? AlertType.spotMaintenance
          : AlertType.spotProblem,
      severity: switch (row['severity']) {
        'CRITICAL' => AlertSeverity.critical,
        'HIGH' => AlertSeverity.high,
        'MEDIUM' => AlertSeverity.medium,
        'LOW' => AlertSeverity.low,
        _ => AlertSeverity.info,
      },
      description: [
        reason,
        if (row['failureType'] case final String failureType) failureType,
        if (row['details'] case final String details when details.isNotEmpty)
          details,
      ].join(' · '),
      zoneId: row['zoneId'] as String? ?? '',
      spotCode: row['spotCode'] as String?,
      spotId: row['spotId'] as String?,
      assignedWorker: worker['name'] as String?,
      occupancyAlertId: row['occupancyAlertId'] as String?,
      sensorOrigin: row['reason'] == 'SENSOR',
      reportReason: reason,
      failureType: row['failureType'] as String?,
      reportNote: row['details'] as String?,
      source: row['fromDriver'] == true
          ? 'Driver'
          : worker['name'] as String? ?? 'Parking Admin',
      detectedAt: created,
      status: closed != null
          ? AlertStatus.resolved
          : acknowledged != null
          ? AlertStatus.monitoring
          : AlertStatus.open,
      actionTaken: row['resolution'] as String?,
      history: [
        AlertEvent(
          at: sourceCreated ?? created,
          actor: sourceCreated != null
              ? 'SpotGo'
              : row['fromDriver'] == true
              ? 'Driver'
              : 'Parking Admin',
          description: sourceCreated != null
              ? 'Alert created'
              : 'Report created',
        ),
        if (reviewed != null && reviewed != maintenance)
          AlertEvent(
            at: reviewed,
            actor: 'Parking Admin',
            description: 'Report reviewed',
          ),
        if (maintenance != null)
          AlertEvent(
            at: maintenance,
            actor: 'Parking Admin',
            description: workerName == null
                ? 'Maintenance started'
                : 'Maintenance assigned to $workerName',
          ),
        if (closed != null)
          AlertEvent(
            at: closed,
            actor: 'Parking Admin',
            description: 'Marked as resolved',
          ),
      ]..sort((left, right) => left.at.compareTo(right.at)),
    );
  }

  @override
  Future<GuestSession> startGuestSession(
    GuestSessionDraft draft, {
    required String actor,
  }) async => _guest(
    await api.object(
      '/guest-parking-sessions',
      method: 'POST',
      body: {
        'spotId': draft.spotId,
        'manualPlate': draft.plate.trim(),
        'physicalPaymentMethod':
            draft.paymentMethod == PhysicalPaymentMethod.cash ? 'CASH' : 'POS',
      },
    ),
  );

  @override
  Future<GuestSession> registerGuestExit(
    String sessionId, {
    required String actor,
  }) async => _guest(
    await api.object(
      '/guest-parking-sessions/$sessionId/exit',
      method: 'POST',
      body: {'physicalPaymentConfirmed': false},
    ),
  );

  @override
  Future<GuestSession> confirmGuestPayment(
    String sessionId, {
    required PhysicalPaymentMethod method,
    String? reference,
    required String actor,
  }) async {
    final recordedMethod = _guests[sessionId]?.paymentMethod;
    if (recordedMethod != null && method != recordedMethod) {
      throw ParkingRuleException(
        'Confirm the method recorded at entry: ${recordedMethod.label}.',
      );
    }
    return _guest(
      await api.object(
        '/guest-parking-sessions/$sessionId/confirm-payment',
        method: 'POST',
        body: {},
      ),
    );
  }

  @override
  Future<OperationalAlert> closeAlert(
    OperationalAlert alert, {
    required monitoring.ResolutionClassification classification,
    required String action,
    required String actor,
  }) => updateAlert(
    alert.id,
    classification: classification.name,
    action: action,
    actionCompleted: true,
    actor: actor,
  );

  @override
  Future<OperationalAlert> updateAlert(
    String alertId, {
    required String classification,
    required String action,
    required bool actionCompleted,
    required String actor,
  }) async {
    final current = _alerts[alertId];
    if (current == null) {
      throw const ParkingRuleException(
        'Alert not found. Refresh and try again.',
      );
    }
    if (current.status == AlertStatus.resolved) {
      throw const ParkingRuleException('The alert is already resolved.');
    }
    if (current.type == AlertType.highOccupancy) {
      throw const ParkingRuleException(
        'Capacity alerts can only be acknowledged and resolve automatically.',
      );
    }
    final cleanAction = action.trim();
    if (cleanAction.isEmpty || cleanAction.length > 1000) {
      throw const ParkingRuleException(
        'Resolution action is required and must be at most 1000 characters.',
      );
    }
    final resolution = _classificationFromLabel(classification);
    final manualReport =
        current.type == AlertType.spotMaintenance ||
        current.type == AlertType.spotProblem;
    final path = manualReport
        ? '/spot-operations/reports/$alertId'
        : '/occupancy-alerts/${current.occupancyAlertId ?? alertId}';
    final actionPath = actionCompleted
        ? !manualReport && current.spotId != null
              ? 'resolve-incident'
              : 'close'
        : 'acknowledge';
    await api.request(
      '$path/$actionPath',
      method: 'POST',
      body: actionCompleted
          ? manualReport
                ? {'action': cleanAction}
                : {
                    'resolutionClassification': _classificationWire(resolution),
                    'resolutionAction': cleanAction,
                  }
          : {},
    );

    final updated = current.copyWith(
      status: actionCompleted ? AlertStatus.resolved : AlertStatus.monitoring,
      classification: _classificationWire(resolution),
      actionTaken: cleanAction,
      history: [
        ...current.history,
        AlertEvent(
          at: DateTime.now(),
          actor: actor,
          description: actionCompleted
              ? 'Alert resolved: $cleanAction'
              : 'Alert acknowledged and left open: $cleanAction',
        ),
      ],
    );
    _alerts[alertId] = updated;
    return updated;
  }

  @override
  Future<void> uploadAlertEvidence({
    required String alertId,
    required List<int> bytes,
    required String contentType,
  }) async {
    final error = validateEvidenceImage(bytes, contentType);
    if (error != null) {
      throw ParkingRuleException(error);
    }
    await api.uploadImage(
      '/occupancy-alerts/$alertId/evidence',
      bytes: bytes,
      contentType: contentType,
    );
  }

  @override
  Future<List<int>> alertEvidence(String alertId) =>
      api.bytes('/occupancy-alerts/$alertId/evidence');

  static String _classificationWire(
    monitoring.ResolutionClassification value,
  ) => switch (value) {
    monitoring.ResolutionClassification.unauthorizedOccupancy =>
      'UNAUTHORIZED_OCCUPANCY',
    monitoring.ResolutionClassification.reservationReassigned =>
      'RESERVATION_REASSIGNED',
    monitoring.ResolutionClassification.sensorRecovered => 'SENSOR_RECOVERED',
    monitoring.ResolutionClassification.falsePositive => 'FALSE_POSITIVE',
    monitoring.ResolutionClassification.other => 'OTHER',
    monitoring.ResolutionClassification.unknown =>
      throw const ParkingRuleException('Choose a resolution classification.'),
  };

  static monitoring.ResolutionClassification _classificationFromLabel(
    String value,
  ) => switch (value) {
    'unauthorizedOccupancy' ||
    'Unauthorized occupancy' ||
    'Unauthorized vehicle' =>
      monitoring.ResolutionClassification.unauthorizedOccupancy,
    'reservationReassigned' || 'Reservation reassigned' || 'Spot reassigned' =>
      monitoring.ResolutionClassification.reservationReassigned,
    'sensorRecovered' ||
    'Sensor recovered' ||
    'Sensor offline' ||
    'Power failure' ||
    'Connectivity issue' ||
    'Hardware damage' => monitoring.ResolutionClassification.sensorRecovered,
    'falsePositive' || 'False positive' || 'Sensor false positive' =>
      monitoring.ResolutionClassification.falsePositive,
    'other' || 'Other' => monitoring.ResolutionClassification.other,
    _ => monitoring.ResolutionClassification.unknown,
  };

  ParkingZone _zone(Json row, Json tenant) {
    final id = row['zoneId'] as String;
    final rules = _json(tenant['rules']);
    final tariff = _json(rules['tariff_rules']);
    final hours = _json(rules['operating_hours']);
    final fraction = (tariff['period_minutes'] as num?)?.toInt() ?? 60;
    final spots = _spots.values.where((spot) => spot.zoneId == id);
    final profiles = row['allowedProfileTypes'] as List<dynamic>? ?? const [];
    return ParkingZone(
      id: id,
      name: row['name'] as String,
      createdAt: _date(row['createdAt']),
      updatedAt: _date(row['updatedAt']),
      address: tenant['address'] as String? ?? '',
      district: rules['district'] as String? ?? _district(tenant['address']),
      opensAtMinutes: hours['opens_at_minutes'] as int? ?? 0,
      closesAtMinutes: hours['closes_at_minutes'] as int? ?? 1439,
      ratePerHour:
          ((tariff['price_per_period'] as num?)?.toDouble() ?? 0) *
          60 /
          (fraction > 0 ? fraction : 60),
      billingFractionMinutes: fraction,
      status: row['status'] == 'ACTIVE'
          ? ZoneStatus.active
          : ZoneStatus.unavailable,
      allowedTypes: spots.map((spot) => spot.type).toSet(),
      authorizedProfiles: {
        if (profiles.contains('PRIVATE')) AccessProfile.standard,
        if (profiles.contains('EMPLOYEE')) AccessProfile.tenantStaff,
        if (profiles.contains('TAXI')) AccessProfile.taxi,
      },
      spotIds: spots.map((spot) => spot.id).toList(),
    );
  }

  GuestSession _guest(Json row) {
    final spotId = row['spotId'] as String;
    return GuestSession(
      id: row['guestSessionId'] as String,
      plate: row['manualPlate'] as String,
      vehicleType: null,
      zoneId: row['zoneId'] as String,
      spotId: spotId,
      spotCode: _spots[spotId]?.code ?? spotId,
      entryAt: DateTime.parse(row['entryAt'] as String),
      expectedDuration: Duration.zero,
      exitAt: _date(row['exitAt']),
      amount: row['exitAt'] == null
          ? null
          : (row['calculatedAmount'] as num?)?.toDouble(),
      paymentMethod: row['physicalPaymentMethod'] == 'POS'
          ? PhysicalPaymentMethod.externalPos
          : PhysicalPaymentMethod.cash,
      paymentConfirmed: row['physicalPaymentConfirmed'] == true,
      status: switch (row['status']) {
        'CLOSED' => GuestSessionStatus.closed,
        'PENDING_REVIEW' => GuestSessionStatus.pendingReview,
        _ => GuestSessionStatus.open,
      },
    );
  }

  OperationalAlert _alert(
    Json row, {
    bool capacity = false,
    Json? conflict,
    AlertType? previousType,
  }) {
    final spot = _spots[row['spotId']];
    final type =
        previousType ??
        (capacity
            ? AlertType.highOccupancy
            : switch (conflict?['conflictType']) {
                'OVERSTAY' => AlertType.overstay,
                'UNEXPECTED_OCCUPANCY' => AlertType.unauthorizedOccupancy,
                'SPACE_NOT_AVAILABLE' ||
                'EXPECTED_OCCUPANCY_MISSING' => AlertType.reservationConflict,
                _ =>
                  row['alertType'] == 'SENSOR_FAILURE'
                      ? AlertType.sensorOffline
                      : AlertType.reservationConflict,
              });
    final createdAt = DateTime.parse(row['createdAt'] as String);
    final acknowledged = _date(row['acknowledgedAt']);
    final closed = _date(row['closedAt'] ?? row['resolvedAt']);
    return OperationalAlert(
      id: row[capacity ? 'capacityAlertId' : 'alertId'] as String,
      type: type,
      severity: switch (row['severity']) {
        'CRITICAL' => AlertSeverity.critical,
        'HIGH' => AlertSeverity.high,
        'MEDIUM' => AlertSeverity.medium,
        'LOW' => AlertSeverity.low,
        _ => AlertSeverity.info,
      },
      description: capacity
          ? 'Occupancy: ${row['occupancyPercentage']}%'
          : (row['sensorReason'] as String?) ?? type.label,
      zoneId: (row['zoneId'] as String?) ?? spot?.zoneId ?? '',
      spotCode: spot?.code,
      spotId: row['spotId'] as String?,
      sensorOrigin: row['healthEventId'] != null,
      source:
          (row['healthEventId'] ?? row['conflictId'] ?? row['snapshotId'] ?? '')
              as String,
      detectedAt: createdAt,
      status: switch (row['status']) {
        'CLOSED' || 'RESOLVED' => AlertStatus.resolved,
        'ACKNOWLEDGED' => AlertStatus.monitoring,
        _ => AlertStatus.open,
      },
      alertType: MonitoringAlertKind.parse(row['alertType']),
      conflictId: row['conflictId'] as String?,
      healthEventId: row['healthEventId'] as String?,
      classification: row['resolutionClassification'] as String?,
      actionTaken: row['resolutionAction'] as String?,
      history: [
        AlertEvent(
          at: createdAt,
          actor: 'SpotGo',
          description: 'Alert created',
        ),
        if (acknowledged != null)
          AlertEvent(
            at: acknowledged,
            actor: 'SpotGo',
            description: 'Alert acknowledged',
          ),
        if (closed != null)
          AlertEvent(
            at: closed,
            actor: 'SpotGo',
            description: 'Alert resolved',
          ),
      ],
    );
  }
}

class _SpotSensorHealth {
  const _SpotSensorHealth({
    required this.health,
    required this.reason,
    required this.sensorId,
  });

  final SensorHealth health;
  final String reason;
  final String? sensorId;
}

Map<String, Json> _index(Iterable<Json> rows, String key) => {
  for (final row in rows)
    if (row[key] is String) row[key] as String: row,
};
Json _json(Object? value) => value is Json ? value : const {};
DateTime? _date(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;
String _district(Object? address) =>
    address is String ? address.split(',').last.trim() : '';

SpotType _spotType(Json row) {
  final features = _json(row['features']);
  if (features['accessible'] == true || row['spotType'] == 'ACCESSIBLE') {
    return SpotType.accessible;
  }
  if (features['ev_charger'] == true || row['spotType'] == 'EV') {
    return SpotType.ev;
  }
  if (features['covered'] == true || row['spotType'] == 'COVERED') {
    return SpotType.covered;
  }
  return SpotType.standard;
}

class FloorPlanPreview {
  const FloorPlanPreview({
    required this.version,
    required this.image,
    required this.spots,
    this.imageError,
  });
  final int version;
  final Uint8List? image;
  final List<FloorPlanSpot> spots;
  final String? imageError;
}

class FloorPlanPublication {
  const FloorPlanPublication({
    required this.zoneId,
    required this.version,
    this.billingStatus,
  });
  final String zoneId;
  final int version;
  final String? billingStatus;
}

class FloorPlanSpot {
  const FloorPlanSpot(
    this.code,
    this.x,
    this.y,
    this.width,
    this.height, {
    this.spotId,
  });
  final String? spotId;
  final String code;
  final double x;
  final double y;
  final double width;
  final double height;

  static FloorPlanSpot? fromJson(Json json) {
    final code = json['code'];
    final x = json['x'];
    final y = json['y'];
    final width = json['width'];
    final height = json['height'];
    if (code is! String ||
        x is! num ||
        y is! num ||
        width is! num ||
        height is! num) {
      return null;
    }
    return FloorPlanSpot(
      code,
      x.toDouble(),
      y.toDouble(),
      width.toDouble(),
      height.toDouble(),
      spotId: json['spot_id'] as String?,
    );
  }
}
