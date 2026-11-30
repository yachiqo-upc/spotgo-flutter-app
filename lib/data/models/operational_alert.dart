enum AlertCategory { sensor, occupancy, reservation, payment }

enum AlertType {
  spotMaintenance('Spot maintenance', AlertCategory.occupancy, [
    'Maintenance completed',
  ]),
  spotProblem('Spot problem', AlertCategory.occupancy, ['Problem resolved']),
  sensorOffline('Sensor offline', AlertCategory.sensor, [
    'Sensor offline',
    'Power failure',
    'Connectivity issue',
    'Hardware damage',
  ]),
  spotUnavailable('Spot unavailable', AlertCategory.sensor, [
    'Unreliable sensor data',
    'Maintenance',
    'Blocked spot',
  ]),
  unauthorizedOccupancy('Unauthorized occupancy', AlertCategory.occupancy, [
    'Unauthorized vehicle',
    'Late guest registration',
    'Sensor false positive',
  ]),
  highOccupancy('High occupancy', AlertCategory.occupancy, [
    'Peak demand',
    'Event traffic',
    'Spots out of service',
  ]),
  reservationConflict('Reservation conflict', AlertCategory.reservation, [
    'Previous session overstay',
    'Spot reassigned',
    'Driver no-show',
  ]),
  overstay('Overstay detected', AlertCategory.reservation, [
    'Overstay confirmed',
    'Tolerance not exceeded',
    'Session closed late',
  ]),
  paymentIssue('Payment issue', AlertCategory.payment, [
    'Outstanding balance',
    'Payment rejected',
    'Duplicate charge review',
  ]);

  const AlertType(this.label, this.category, this.classifications);

  final String label;
  final AlertCategory category;
  final List<String> classifications;
}

enum AlertSeverity {
  critical('Critical'),
  high('High'),
  medium('Medium'),
  low('Low'),
  info('Info');

  const AlertSeverity(this.label);

  final String label;
}

enum AlertStatus {
  open('Open'),
  monitoring('Monitoring'),
  resolved('Resolved');

  const AlertStatus(this.label);

  final String label;
}

enum MonitoringAlertKind {
  occupancyConflict,
  sensorFailure,
  unknown;

  static MonitoringAlertKind parse(Object? value) => switch (value) {
    'OCCUPANCY_CONFLICT' => MonitoringAlertKind.occupancyConflict,
    'SENSOR_FAILURE' => MonitoringAlertKind.sensorFailure,
    _ => MonitoringAlertKind.unknown,
  };
}

class AlertEvent {
  const AlertEvent({
    required this.at,
    required this.actor,
    required this.description,
  });

  final DateTime at;
  final String actor;
  final String description;
}

class OperationalAlert {
  const OperationalAlert({
    required this.id,
    required this.type,
    required this.severity,
    required this.description,
    required this.zoneId,
    required this.source,
    required this.detectedAt,
    required this.status,
    required this.history,
    this.alertType = MonitoringAlertKind.unknown,
    this.conflictId,
    this.healthEventId,
    this.spotCode,
    this.spotId,
    this.assignedWorker,
    this.occupancyAlertId,
    this.sensorOrigin = false,
    this.reportReason,
    this.failureType,
    this.reportNote,
    this.classification,
    this.actionTaken,
  });

  final String id;
  final AlertType type;
  final AlertSeverity severity;
  final String description;
  final String zoneId;
  final String? spotCode;
  final String? spotId;
  final String? assignedWorker;
  final String? occupancyAlertId;
  final bool sensorOrigin;
  final String? reportReason;
  final String? failureType;
  final String? reportNote;

  /// Sensor, session or reservation that originated the alert.
  final String source;
  final DateTime detectedAt;
  final AlertStatus status;
  final MonitoringAlertKind alertType;
  final String? conflictId;
  final String? healthEventId;
  final String? classification;
  final String? actionTaken;
  final List<AlertEvent> history;

  String get title => type.label;
  bool get isPending => status != AlertStatus.resolved;
  bool get isCritical =>
      severity == AlertSeverity.high || severity == AlertSeverity.critical;

  OperationalAlert copyWith({
    AlertStatus? status,
    String? classification,
    String? actionTaken,
    List<AlertEvent>? history,
  }) {
    return OperationalAlert(
      id: id,
      type: type,
      severity: severity,
      description: description,
      zoneId: zoneId,
      spotCode: spotCode,
      spotId: spotId,
      assignedWorker: assignedWorker,
      occupancyAlertId: occupancyAlertId,
      sensorOrigin: sensorOrigin,
      reportReason: reportReason,
      failureType: failureType,
      reportNote: reportNote,
      source: source,
      detectedAt: detectedAt,
      status: status ?? this.status,
      alertType: alertType,
      conflictId: conflictId,
      healthEventId: healthEventId,
      classification: classification ?? this.classification,
      actionTaken: actionTaken ?? this.actionTaken,
      history: history ?? this.history,
    );
  }
}
