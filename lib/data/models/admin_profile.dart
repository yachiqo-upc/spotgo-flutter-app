class AdminProfile {
  const AdminProfile({
    required this.id,
    required this.accountId,
    required this.firstName,
    required this.lastName,
    required this.phone,
  });

  factory AdminProfile.fromJson(Map<String, dynamic> json) => AdminProfile(
    id: json['id'] as String? ?? '',
    accountId: json['accountId'] as String? ?? '',
    firstName: json['firstName'] as String? ?? '',
    lastName: json['lastName'] as String? ?? '',
    phone: json['phone'] as String? ?? '',
  );

  final String id;
  final String accountId;
  final String firstName;
  final String lastName;
  final String phone;

  String get fullName => '$firstName $lastName'.trim();
}
