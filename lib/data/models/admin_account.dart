enum UserRole { parkingAdmin, superAdmin, driver, unknown }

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
    this.firstName = '',
    this.lastName = '',
    this.phone = '',
  });

  final String id;
  final String fullName;
  final String email;
  final UserRole role;
  final bool enabled;
  final String facilityName;
  final String district;
  final String firstName;
  final String lastName;
  final String phone;

  bool get canUseAdminApp => enabled && role == UserRole.parkingAdmin;
}
