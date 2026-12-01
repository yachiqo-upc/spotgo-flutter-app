import 'dart:convert';
import 'dart:typed_data';

import '../../domain/parking_rules.dart';
import '../../domain/occupancy_report.dart';
import '../models/guest_session.dart';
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

  final _zones = <String, Json>{};
  final _spots = <String, ParkingSpot>{};
  final _guests = <String, GuestSession>{};
  final _alerts = <String, OperationalAlert>{};
  static const _structureAge = Duration(seconds: 30);
  static const _reportAge = Duration(seconds: 12);
  static const _live = Duration.zero;
  int _cacheSessionVersion = -1;
  final _occupancyPlans =
      <String, ({Future<FloorPlanPreview?> future, DateTime startedAt})>{};

  Future<FloorPlanPreview?> occupancyFloorPlan(String zoneId) {
    _ensureSession();
    final existing = _occupancyPlans[zoneId];
    final now = DateTime.now();
    if (existing != null &&
        now.difference(existing.startedAt) < _structureAge) {
      return existing.future;
    }
    late final Future<FloorPlanPreview?> future;
    future = currentFloorPlan(zoneId, includeImage: false).then(
      (plan) => plan,
      onError: (Object error, StackTrace stackTrace) {
        if (identical(_occupancyPlans[zoneId]?.future, future)) {
          _occupancyPlans.remove(zoneId);
        }
        Error.throwWithStackTrace(error, stackTrace);
      },
    );
    _occupancyPlans[zoneId] = (future: future, startedAt: now);
    return future;
  }

  void invalidateOccupancyPlans() {
    _occupancyPlans.clear();
    api.invalidateReads('/floor-plans/current');
  }

  void _ensureSession() {
    if (_cacheSessionVersion == api.sessionVersion) return;
    _cacheSessionVersion = api.sessionVersion;
    _zones.clear();
    _spots.clear();
    _guests.clear();
    _alerts.clear();
    _occupancyPlans.clear();
  }

  Json get _tenant {
    _ensureSession();
    return api.tenant ??
        (throw const ParkingRuleException(
          'Your session has ended. Sign in again.',
        ));
  }

  Future<List<Json>> _readList(
    String path,
    Duration maxAge, [
    Map<String, String>? query,
  ]) async =>
      (await api.request(path, query: query, cacheFor: maxAge) as List<dynamic>)
          .cast<Json>();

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
    final previous = _tenant;
    final updated = await api.object(
      '/tenants/${previous['tenantId']}',
      cacheFor: _structureAge,
    );
    if (identical(api.tenant, previous)) api.tenant = updated;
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
    required String email,
    required String phone,
    required String website,
    required int opens,
    required int closes,
    required double price,
    required int minutes,
  }) async {
    final path = '/tenants/${_tenant['tenantId']}';
    final tenant = await api.object(path);
    final rules = _json(tenant['rules']);
    await _updateTenant(
      path,
      tenant,
      tenant['address'] as String,
      {
        ...rules,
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
      },
      contact: {'email': email, 'phone': phone, 'website': website},
    );
  }

  Json get parkingContact => _json(_tenant['contactData']);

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
    Json rules, {
    Json? contact,
  }) async {
    api.tenant = await api.object(
      path,
      method: 'PUT',
      body: {
        'name': tenant['name'],
        'address': address,
        'coordinates': tenant['coordinates'],
        'contactData': contact ?? tenant['contactData'],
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
      cacheFor: _structureAge,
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
          cacheFor: _structureAge,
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
    _occupancyPlans.remove(zoneId);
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
    final tenantQuery = {'tenantId': tenant['tenantId'] as String};
    final session = api.sessionVersion;
    final now = DateTime.now().toUtc();
    final zoneRowsFuture = _readList(
      '/parking-zones',
      _structureAge,
      tenantQuery,
    );
    final zoneDetailsFuture = zoneRowsFuture.then(
      (zones) => Future.wait(
        zones.map((zone) async {
          if (session != api.sessionVersion) {
            throw const ParkingRuleException(
              'Your session has ended. Sign in again.',
            );
          }
          final zoneId = zone['zoneId'] as String;
          final results = await Future.wait([
            _readList('/parking-spots', _structureAge, {'zoneId': zoneId}),
            api.list('/parking-spots/availability', {
              'zoneId': zoneId,
              'startAt': now
                  .subtract(const Duration(seconds: 1))
                  .toIso8601String(),
              'endAt': now.add(const Duration(minutes: 1)).toIso8601String(),
            }),
          ]);
          return (zone: zone, spots: results[0], availability: results[1]);
        }),
      ),
    );
    final sharedReads = Future.wait([
      zoneRowsFuture,
      _readList('/guest-parking-sessions', _live),
      _readList('/reservations', _live),
      api.list('/occupancy-sensors', tenantQuery),
      _readList('/occupancy-alerts', _live, tenantQuery),
      _readList('/capacity-alerts', _live, tenantQuery),
      api.list('/occupancy-conflicts', tenantQuery),
      api.list('/outstanding-balances'),
      api.list('/spot-operations/reports'),
      _readList('/spot-operations/staff-assignments', _live),
    ]);
    final (groups, zoneDetails) = await (sharedReads, zoneDetailsFuture).wait;
    final employeeAssignments = <String, List<EmployeeAssignment>>{};
    for (final assignment in groups[9].map(_employeeAssignment)) {
      (employeeAssignments[assignment.spotId] ??= []).add(assignment);
    }
    final zoneRows = groups[0];
    final guestRows = groups[1];
    final reservations = groups[2];
    final sensors = _index(
      groups[3].where((row) => row['status'] == 'ACTIVE'),
      'spotId',
    );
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

    final loadedSpots = zoneDetails.map((details) {
      final zone = details.zone;
      final zoneId = zone['zoneId'] as String;
      final availability = _index(details.availability, 'spotId');
      return details.spots.map((row) {
        final id = row['spotId'] as String;
        final state = availability[id];
        final sensor = sensors[id];
        final occupancy = switch (state?['physicalOccupancy']) {
          'AVAILABLE' => OccupancyStatus.available,
          'OCCUPIED' => OccupancyStatus.occupied,
          _ => OccupancyStatus.unavailable,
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
                    tenant['status'] == 'ACTIVE' &&
                    state?['reason'] != 'NOT_OPERATIONAL' =>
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
              : reservation != null ||
                    state?['reason'] == 'RESERVATION_OR_OPEN_STAY' &&
                        !openGuests.containsKey(id)
              ? ReservationState.reserved
              : ReservationState.none,
          reservationCode: root?['reservationId'] as String?,
          reservationStartAt: _date(root?['startAt']),
          reservationEndAt: _date(tail?['endAt']),
          sensorId: sensor?['sensorId'] as String? ?? '',
          sensorHealth: sensor == null
              ? SensorHealth.notAssigned
              : occupancy == OccupancyStatus.unavailable
              ? SensorHealth.failed
              : SensorHealth.healthy,
          lastReadingAt:
              _date(sensor?['lastSeenAt']) ??
              DateTime.fromMillisecondsSinceEpoch(0),
          guestSessionId: openGuests[id]?['guestSessionId'] as String?,
        );
      }).toList();
    });
    if (session != api.sessionVersion) {
      throw const ParkingRuleException(
        'Your session has ended. Sign in again.',
      );
    }
    final spots = loadedSpots.expand((items) => items).toList();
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

  /// Occupancy report of the facility for [range] (US08).
  ///
  /// Occupancy comes from the capacity snapshots of the tenant: the backend
  /// stores one row per zone plus a row with a `null` zone for the whole
  /// facility. Guest sessions, reservations and alerts are restricted to the
  /// same period, so counters never mix ranges. The backend marks the
  /// exceeded times with the `OVERSTAYED` reservation status and the
  /// missed reservations with `NO_SHOW`.
  @override
  Future<OccupancyReport> fetchOccupancyReport(
    ReportRange range, {
    String? zoneId,
  }) async {
    final tenantQuery = {'tenantId': _tenant['tenantId'] as String};
    final groups = await Future.wait([
      _readList('/capacity-snapshots', _reportAge, tenantQuery),
      _readList('/guest-parking-sessions', _reportAge),
      _readList('/reservations', _reportAge),
      _readList('/occupancy-alerts', _reportAge, tenantQuery),
      _readList('/capacity-alerts', _reportAge, tenantQuery),
    ]);
    final now = DateTime.now();
    final (start, end) = range.interval(now);
    bool inRange(DateTime? at) =>
        at != null && !at.isBefore(start) && !at.isAfter(end);
    DateTime? localDate(Object? value) => _date(value)?.toLocal();

    final samples = <OccupancySample>[];
    for (final row in groups[0]) {
      final percentage = row['percentage'];
      final observed = localDate(row['observedAt']);
      if (!inRange(observed) || percentage is! num) continue;
      final sampleZone = row['zoneId'];
      if (zoneId != null && sampleZone != zoneId) continue;
      samples.add(
        OccupancySample(
          occupancy: percentage.toDouble() / 100,
          at: observed!,
          zoneId: sampleZone is String ? sampleZone : null,
        ),
      );
    }

    var completed = 0;
    for (final row in groups[1]) {
      if (row['status'] != 'CLOSED' ||
          (zoneId != null && row['zoneId'] != zoneId)) {
        continue;
      }
      final closedAt = localDate(row['exitAt']) ?? localDate(row['entryAt']);
      if (inRange(closedAt)) completed++;
    }

    var noShows = 0;
    var overstays = 0;
    for (final row in groups[2]) {
      final status = row['status'];
      if (status != 'NO_SHOW' && status != 'OVERSTAYED') continue;
      if (zoneId != null && row['zoneId'] != zoneId) continue;
      if (!inRange(localDate(row['updatedAt'] ?? row['startAt']))) continue;
      if (status == 'NO_SHOW') {
        noShows++;
      } else {
        overstays++;
      }
    }

    var incidents = 0;
    for (final alerts in [groups[3], groups[4]]) {
      for (final row in alerts) {
        final alertZone = row['zoneId'] ?? _spots[row['spotId']]?.zoneId;
        if (zoneId != null && alertZone != zoneId) continue;
        if (inRange(localDate(row['createdAt']))) incidents++;
      }
    }

    return OccupancyReport.from(
      range: range,
      now: now,
      samples: samples,
      completedGuestSessions: completed,
      noShows: noShows,
      overstays: overstays,
      incidents: incidents,
    );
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
        ? await api.request(
            '/parking-zones',
            method: 'POST',
            body: body,
            query: {'tenantId': tenant['tenantId'] as String},
          ) as Json
        : await api.object(
            '/parking-zones/${zone.id}',
            method: 'PUT',
            body: body,
          );
    _occupancyPlans.remove(zone.id);
    return _zone(row, tenant);
  }

  Future<Json> reservationOperatorDetails(String reservationId) =>
      api.object('/reservations/$reservationId/operator-details');

  Future<void> deleteZone(String zoneId) async {
    await api.request('/parking-zones/$zoneId', method: 'DELETE');
    _occupancyPlans.remove(zoneId);
  }

  Future<List<Json>> spotWorkers() =>
      _readList('/spot-operations/staff', _structureAge);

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

  Future<List<EmployeeAssignment>> staffAssignments() async => (await _readList(
    '/spot-operations/staff-assignments',
    _reportAge,
  )).map(_employeeAssignment).toList();

  Future<void> assignStaffSpot(Json body, {String? assignmentId}) async {
    await api.object(
      '/spot-operations/staff-assignments${assignmentId == null ? '' : '/$assignmentId'}',
      method: assignmentId == null ? 'POST' : 'PUT',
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
    workerId: _json(row['worker'])['id'] as String,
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
  Future<OperationalAlert> updateAlert(
    String alertId, {
    required String classification,
    required String action,
    required bool actionCompleted,
    required String actor,
  }) async {
    final existing = _alerts[alertId];
    if (existing == null) {
      throw const ParkingRuleException(
        'Alert not found. Refresh and try again.',
      );
    }
    final capacity = existing.type == AlertType.highOccupancy;
    if (existing.type == AlertType.spotMaintenance ||
        existing.type == AlertType.spotProblem) {
      final actionPath = actionCompleted ? 'close' : 'acknowledge';
      return _spotReport(
        await api.object(
          '/spot-operations/reports/$alertId/$actionPath',
          method: 'POST',
          body: actionCompleted ? {'action': action.trim()} : {},
        ),
      );
    }
    if (capacity && actionCompleted) {
      throw const ParkingRuleException(
        'Capacity alerts close automatically when occupancy falls below the threshold.',
      );
    }
    final path = capacity ? '/capacity-alerts' : '/occupancy-alerts';
    if (!actionCompleted && existing.status == AlertStatus.monitoring) {
      return existing;
    }
    final row = await api.object(
      '$path/$alertId/${actionCompleted ? (existing.spotId != null ? 'resolve-incident' : 'close') : 'acknowledge'}',
      method: 'POST',
      body: actionCompleted
          ? {
              'resolutionClassification': switch (classification) {
                'Unauthorized vehicle' => 'UNAUTHORIZED_OCCUPANCY',
                'Spot reassigned' => 'RESERVATION_REASSIGNED',
                'Sensor false positive' => 'FALSE_POSITIVE',
                'Sensor offline' ||
                'Power failure' ||
                'Connectivity issue' ||
                'Hardware damage' => 'SENSOR_RECOVERED',
                _ => 'OTHER',
              },
              'resolutionAction':
                  existing.type.category == AlertCategory.sensor &&
                      classification != 'Other'
                  ? '$classification — ${action.trim()}'
                  : action.trim(),
            }
          : {},
    );
    return _alert(row, capacity: capacity, previousType: existing.type);
  }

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
