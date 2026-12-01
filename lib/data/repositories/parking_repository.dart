import '../models/guest_session.dart';
import '../models/operational_alert.dart';
import '../models/parking_snapshot.dart';
import '../models/parking_zone.dart';
import '../../domain/occupancy_report.dart';

class GuestSessionDraft {
  const GuestSessionDraft({
    required this.plate,
    required this.vehicleType,
    required this.spotId,
    required this.expectedDuration,
    this.color,
    this.paymentMethod = PhysicalPaymentMethod.cash,
  });

  final String plate;
  final VehicleType vehicleType;
  final String? color;
  final String spotId;
  final Duration expectedDuration;
  final PhysicalPaymentMethod paymentMethod;
}

/// Contract for Parking Infrastructure and Occupancy & Monitoring services.
/// Mutations throw `ParkingRuleException` when a business rule rejects them.
abstract interface class ParkingRepository {
  Future<ParkingSnapshot> fetchSnapshot();

  /// Occupancy report of the facility for [range], grouped by period and zone
  /// (US08).
  ///
  /// The result only reflects records that exist inside the period; occupancy
  /// stays `null` and counters stay `0` when the period has none, so the UI
  /// can say there is no data instead of inventing values.
  Future<OccupancyReport> fetchOccupancyReport(
    ReportRange range, {
    String? zoneId,
  });

  Future<ParkingZone> saveZone(ParkingZone zone, {required String actor});

  Future<GuestSession> startGuestSession(
    GuestSessionDraft draft, {
    required String actor,
  });

  Future<GuestSession> registerGuestExit(
    String sessionId, {
    required String actor,
  });

  Future<GuestSession> confirmGuestPayment(
    String sessionId, {
    required PhysicalPaymentMethod method,
    String? reference,
    required String actor,
  });

  Future<OperationalAlert> updateAlert(
    String alertId, {
    required String classification,
    required String action,
    required bool actionCompleted,
    required String actor,
  });
}
