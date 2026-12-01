import 'parking_spot.dart';

enum ZoneStatus {
  active('Available'),
  unavailable('Unavailable');

  const ZoneStatus(this.label);

  final String label;
}

/// Driver profile categories that may use a zone (US02). Sample categories
/// until the Profiles service exposes the real catalogue.
enum AccessProfile {
  standard('Standard Drivers'),
  subscriber('Plan subscribers'),
  accessible('Accessible permit'),
  tenantStaff('Tenant staff'),
  taxi('Taxi drivers');

  const AccessProfile(this.label);

  final String label;
}

class ParkingZone {
  const ParkingZone({
    required this.id,
    required this.name,
    required this.address,
    required this.district,
    required this.opensAtMinutes,
    required this.closesAtMinutes,
    required this.ratePerHour,
    required this.billingFractionMinutes,
    required this.status,
    required this.allowedTypes,
    required this.authorizedProfiles,
    required this.spotIds,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String name;
  final String address;
  final String district;

  /// Operating hours as minutes since midnight.
  final int opensAtMinutes;
  final int closesAtMinutes;
  final double ratePerHour;
  final int billingFractionMinutes;
  final ZoneStatus status;
  final Set<SpotType> allowedTypes;
  final Set<AccessProfile> authorizedProfiles;
  final List<String> spotIds;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  int get totalSpots => spotIds.length;
  bool get isActive => status == ZoneStatus.active;
  bool get allowsStaffAssignments =>
      isActive && authorizedProfiles.contains(AccessProfile.tenantStaff);

  ParkingZone copyWith({
    String? name,
    String? address,
    String? district,
    int? opensAtMinutes,
    int? closesAtMinutes,
    double? ratePerHour,
    int? billingFractionMinutes,
    ZoneStatus? status,
    Set<SpotType>? allowedTypes,
    Set<AccessProfile>? authorizedProfiles,
    List<String>? spotIds,
  }) {
    return ParkingZone(
      id: id,
      name: name ?? this.name,
      address: address ?? this.address,
      district: district ?? this.district,
      opensAtMinutes: opensAtMinutes ?? this.opensAtMinutes,
      closesAtMinutes: closesAtMinutes ?? this.closesAtMinutes,
      ratePerHour: ratePerHour ?? this.ratePerHour,
      billingFractionMinutes:
          billingFractionMinutes ?? this.billingFractionMinutes,
      status: status ?? this.status,
      allowedTypes: allowedTypes ?? this.allowedTypes,
      authorizedProfiles: authorizedProfiles ?? this.authorizedProfiles,
      spotIds: spotIds ?? this.spotIds,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }
}
