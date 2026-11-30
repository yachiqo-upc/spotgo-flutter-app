import 'employee_assignment.dart';

enum SpotType {
  standard('STD', 'Standard'),
  covered('COV', 'Covered'),
  ev('EV', 'EV'),
  accessible('ACC', 'Accessible');

  const SpotType(this.code, this.label);

  final String code;
  final String label;
}

/// Physical state reported by the occupancy sensor.
enum OccupancyStatus {
  available('Available'),
  occupied('Occupied'),
  unavailable('Unavailable'),
  unknown('Unknown');

  const OccupancyStatus(this.label);

  final String label;
}

/// Reservation lifecycle seen from the spot, kept apart from occupancy.
enum ReservationState {
  none('No reservation'),
  reserved('Reserved'),
  active('Active reservation');

  const ReservationState(this.label);

  final String label;
}

enum SensorHealth {
  healthy('Online'),
  degraded('Degraded'),
  failed('Offline'),
  notAssigned('Not assigned');

  const SensorHealth(this.label);

  final String label;
}

/// Availability shown to operators, derived from the independent states.
enum SpotAvailability {
  available('Available'),
  reserved('Reserved'),
  employeeReserved('Employee reserved'),
  occupied('Occupied'),
  inactive('Inactive'),
  maintenance('Maintenance'),
  unavailable('Unavailable');

  const SpotAvailability(this.label);

  final String label;
}

enum SpotOperationalStatus { active, inactive, maintenance, unavailable }

class ParkingSpot {
  const ParkingSpot({
    required this.id,
    required this.code,
    required this.zoneId,
    required this.type,
    required this.occupancy,
    required this.reservation,
    required this.sensorId,
    required this.sensorHealth,
    required this.lastReadingAt,
    this.bookable = true,
    this.operationalStatus = 'ACTIVE',
    this.availabilityReason = '',
    this.sensorHealthReason = '',
    this.reservationCode,
    this.reservationStartAt,
    this.reservationEndAt,
    this.guestSessionId,
    this.operationalStatus = SpotOperationalStatus.active,
    this.hasEvCharger = false,
    this.hasCover = false,
    this.isAccessible = false,
    this.unavailableReason,
    this.employeeAssignments = const [],
  });

  final String id;
  final String code;
  final String zoneId;
  final SpotType type;
  final OccupancyStatus occupancy;
  final ReservationState reservation;
  final String? reservationCode;
  final DateTime? reservationStartAt;
  final DateTime? reservationEndAt;
  final String sensorId;
  final SensorHealth sensorHealth;
  final DateTime lastReadingAt;
  final bool bookable;
  final String operationalStatus;
  final String availabilityReason;
  final String sensorHealthReason;
  final String? guestSessionId;

  final SpotOperationalStatus operationalStatus;
  final bool hasEvCharger;
  final bool hasCover;
  final bool isAccessible;
  final String? unavailableReason;
  final List<EmployeeAssignment> employeeAssignments;
  EmployeeAssignment? get employeeAssignment => employeeAssignments
      .where((assignment) => assignment.activeNow)
      .firstOrNull;

  Set<SpotType> get labels {
    final features = {
      if (hasCover || type == SpotType.covered) SpotType.covered,
      if (hasEvCharger || type == SpotType.ev) SpotType.ev,
      if (isAccessible || type == SpotType.accessible) SpotType.accessible,
    };
    return features.isEmpty ? {SpotType.standard} : features;
  }

  bool get hasSensor => sensorHealth != SensorHealth.notAssigned;
  bool get sensorReliable => hasSensor && sensorHealth != SensorHealth.failed;

  SpotAvailability get availability {
    if (operationalStatus == SpotOperationalStatus.maintenance) {
      return SpotAvailability.maintenance;
    }
    if (operationalStatus == SpotOperationalStatus.unavailable) {
      return SpotAvailability.unavailable;
    }
    if (operationalStatus == SpotOperationalStatus.inactive) {
      return SpotAvailability.inactive;
    }
    if (unavailableReason == 'OPEN_PROBLEM_REPORT') {
      return SpotAvailability.unavailable;
    }
    if (employeeAssignment != null &&
        guestSessionId == null &&
        reservation != ReservationState.active) {
      return SpotAvailability.employeeReserved;
    }
    if (!hasSensor) {
      if (guestSessionId != null || reservation == ReservationState.active) {
        return SpotAvailability.occupied;
      }
      if (reservation == ReservationState.reserved) {
        return SpotAvailability.reserved;
      }
      return SpotAvailability.unavailable;
    }
    if (!sensorReliable || occupancy == OccupancyStatus.unavailable) {
      return SpotAvailability.unavailable;
    }
    if (occupancy == OccupancyStatus.occupied ||
        guestSessionId != null ||
        reservation == ReservationState.active) {
      return SpotAvailability.occupied;
    }
    if (reservation == ReservationState.reserved) {
      return SpotAvailability.reserved;
    }
    return SpotAvailability.available;
  }

  bool get canStartGuestSession =>
      bookable && availability == SpotAvailability.available;

  String get availabilityReasonLabel {
    if (availabilityReason.isEmpty) return 'Availability unavailable';
    return _reasonLabel(availabilityReason);
  }

  String get sensorHealthReasonLabel =>
      sensorHealthReason.isEmpty ? '' : _reasonLabel(sensorHealthReason);

  static String _reasonLabel(String reason) {
    const knownReasons = {
      'FUTURE_SLOT_NO_KNOWN_BLOCK': 'No known block for this time slot',
      'RESERVATION_OR_OPEN_STAY': 'Reservation or guest session in progress',
      'NO_ACTIVE_SENSOR': 'No active sensor',
    };
    return knownReasons[reason] ??
        reason
            .replaceAll('_', ' ')
            .toLowerCase()
            .replaceFirstMapped(
              RegExp(r'^[a-z]'),
              (match) => match[0]!.toUpperCase(),
            );
  }

  /// Occupied without an active reservation or guest session (US06).
  bool get hasUnvalidatedOccupancy =>
      operationalStatus == SpotOperationalStatus.active &&
      sensorReliable &&
      occupancy == OccupancyStatus.occupied &&
      reservation != ReservationState.active &&
      guestSessionId == null;

  bool get hasIssue =>
      (hasSensor && !sensorReliable) || hasUnvalidatedOccupancy;

  ParkingSpot copyWith({
    String? zoneId,
    OccupancyStatus? occupancy,
    ReservationState? reservation,
    SensorHealth? sensorHealth,
    bool? bookable,
    String? availabilityReason,
    String? sensorHealthReason,
    DateTime? lastReadingAt,
    String? guestSessionId,
    bool clearGuestSession = false,
  }) {
    return ParkingSpot(
      id: id,
      operationalStatus: operationalStatus,
      code: code,
      zoneId: zoneId ?? this.zoneId,
      type: type,
      hasEvCharger: hasEvCharger,
      hasCover: hasCover,
      isAccessible: isAccessible,
      unavailableReason: unavailableReason,
      employeeAssignments: employeeAssignments,
      occupancy: occupancy ?? this.occupancy,
      reservation: reservation ?? this.reservation,
      reservationCode: reservationCode,
      reservationStartAt: reservationStartAt,
      reservationEndAt: reservationEndAt,
      sensorId: sensorId,
      sensorHealth: sensorHealth ?? this.sensorHealth,
      lastReadingAt: lastReadingAt ?? this.lastReadingAt,
      bookable: bookable ?? this.bookable,
      operationalStatus: operationalStatus,
      availabilityReason: availabilityReason ?? this.availabilityReason,
      sensorHealthReason: sensorHealthReason ?? this.sensorHealthReason,
      guestSessionId: clearGuestSession
          ? null
          : guestSessionId ?? this.guestSessionId,
    );
  }
}
