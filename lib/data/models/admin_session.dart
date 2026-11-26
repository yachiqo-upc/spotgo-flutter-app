class AdminSession {
  const AdminSession({
    required this.id,
    required this.accountId,
    required this.status,
    required this.usable,
    this.lastActivityAt,
    this.revokedAt,
    this.createdAt,
    this.expiresAt,
  });

  factory AdminSession.fromJson(Map<String, dynamic> json) => AdminSession(
    id: json['id'] as String? ?? '',
    accountId: json['accountId'] as String? ?? '',
    status: json['status'] as String? ?? 'UNKNOWN',
    usable: json['usable'] == true,
    lastActivityAt: _parseDate(json['lastActivityAt']),
    revokedAt: _parseDate(json['revokedAt']),
    createdAt: _parseDate(json['createdAt']),
    expiresAt: _parseDate(json['expiresAt']),
  );

  final String id;
  final String accountId;
  final String status;
  final bool usable;
  final DateTime? lastActivityAt;
  final DateTime? revokedAt;
  final DateTime? createdAt;
  final DateTime? expiresAt;
}

DateTime? _parseDate(Object? value) =>
    value is String ? DateTime.tryParse(value)?.toUtc() : null;
