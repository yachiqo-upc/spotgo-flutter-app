enum UserRole { parkingAdmin, superAdmin, driver }

/// Account provisioned by SuperAdmin. Only enabled Parking Admin accounts
/// can use this app.
class AdminAccount {
  const AdminAccount({
    required this.id,
    required this.fullName,
    required this.email,
    required this.role,
    required this.enabled,
    required this.facilityName,
    required this.district,
    this.facilityEmail,
    this.facilityPhone,
    this.facilityWebsite,
  });

  final String id;
  final String fullName;
  final String email;
  final UserRole role;
  final bool enabled;
  final String facilityName;
  final String district;
  final String? facilityEmail;
  final String? facilityPhone;
  final String? facilityWebsite;

  bool get canUseAdminApp => enabled && role == UserRole.parkingAdmin;
}
