enum PaymentStatus {
  initiated('INITIATED', 'Awaiting payment'),
  pending('PENDING', 'Pending confirmation'),
  reconciliationRequired('RECONCILIATION_REQUIRED', 'Pending confirmation'),
  approved('APPROVED', 'Paid'),
  rejected('REJECTED', 'Declined'),
  cancelled('CANCELLED', 'Cancelled'),
  unknown('UNKNOWN', 'Unknown');

  const PaymentStatus(this.value, this.label);

  final String value;
  final String label;

  bool get isFinal => this == approved || this == rejected || this == cancelled;

  static PaymentStatus fromJson(Object? value) => values.firstWhere(
    (status) => status.value == value,
    orElse: () => unknown,
  );
}

enum PaymentOperationType {
  reservation('RESERVATION'),
  subscription('SUBSCRIPTION'),
  subscriptionAdjustment('SUBSCRIPTION_ADJUSTMENT'),
  additionalCharge('ADDITIONAL_CHARGE'),
  refund('REFUND'),
  unknown('UNKNOWN');

  const PaymentOperationType(this.value);

  final String value;

  static PaymentOperationType fromJson(Object? value) =>
      values.firstWhere((type) => type.value == value, orElse: () => unknown);
}

enum BillingDocumentType {
  electronicReceipt('ELECTRONIC_RECEIPT'),
  electronicInvoice('ELECTRONIC_INVOICE'),
  unknown('UNKNOWN');

  const BillingDocumentType(this.value);

  final String value;

  static BillingDocumentType fromJson(Object? value) =>
      values.firstWhere((type) => type.value == value, orElse: () => unknown);
}

enum SubscriptionStatus {
  active('ACTIVE'),
  paused('PAUSED'),
  expired('EXPIRED'),
  cancelled('CANCELLED'),
  pastDue('PAST_DUE'),
  unknown('UNKNOWN');

  const SubscriptionStatus(this.value);

  final String value;

  static SubscriptionStatus fromJson(Object? value) => values.firstWhere(
    (status) => status.value == value,
    orElse: () => unknown,
  );
}

enum PaymentTokenStatus {
  active('ACTIVE'),
  revoked('REVOKED'),
  unknown('UNKNOWN');

  const PaymentTokenStatus(this.value);

  final String value;

  static PaymentTokenStatus fromJson(Object? value) => values.firstWhere(
    (status) => status.value == value,
    orElse: () => unknown,
  );
}

enum RefundStatus {
  requested('REQUESTED'),
  processed('PROCESSED'),
  unknown('UNKNOWN');

  const RefundStatus(this.value);

  final String value;

  static RefundStatus fromJson(Object? value) => values.firstWhere(
    (status) => status.value == value,
    orElse: () => unknown,
  );
}

enum AdditionalChargeStatus {
  open('OPEN'),
  paid('PAID'),
  unknown('UNKNOWN');

  const AdditionalChargeStatus(this.value);

  final String value;

  static AdditionalChargeStatus fromJson(Object? value) => values.firstWhere(
    (status) => status.value == value,
    orElse: () => unknown,
  );
}

enum BalanceStatus {
  open('OPEN'),
  paid('PAID'),
  writtenOff('WRITTEN_OFF'),
  unknown('UNKNOWN');

  const BalanceStatus(this.value);

  final String value;

  static BalanceStatus fromJson(Object? value) => values.firstWhere(
    (status) => status.value == value,
    orElse: () => unknown,
  );
}

int billingAmountToCents(Object? value) {
  if (value is! num || !value.isFinite) {
    throw FormatException('Expected a finite numeric billing amount.');
  }
  return (value * 100).round();
}

String requiredBillingString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is String && value.isNotEmpty) return value;
  throw FormatException('Missing billing field "$key".');
}

String? optionalBillingString(Object? value) =>
    value is String && value.isNotEmpty ? value : null;

int requiredBillingInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is num && value.isFinite) return value.toInt();
  throw FormatException('Missing numeric billing field "$key".');
}

DateTime requiredBillingDate(Map<String, dynamic> json, String key) {
  final value = requiredBillingString(json, key);
  return DateTime.parse(value);
}

DateTime? optionalBillingDate(Object? value) {
  final text = optionalBillingString(value);
  return text == null ? null : DateTime.parse(text);
}
