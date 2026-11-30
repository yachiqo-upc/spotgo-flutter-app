import 'billing_types.dart';

class DigitalPayment {
  const DigitalPayment({
    required this.paymentId,
    required this.tokenId,
    required this.operationType,
    required this.amountCents,
    required this.currency,
    required this.status,
    required this.createdAt,
    this.resultReference,
    this.approvedAt,
  });

  final String paymentId;
  final String? tokenId;
  final PaymentOperationType operationType;
  final int amountCents;
  final String currency;
  final PaymentStatus status;
  final String? resultReference;
  final DateTime createdAt;
  final DateTime? approvedAt;

  factory DigitalPayment.fromJson(Map<String, dynamic> json) => DigitalPayment(
    paymentId: requiredBillingString(json, 'paymentId'),
    tokenId: optionalBillingString(json['tokenId']),
    operationType: PaymentOperationType.fromJson(json['operationType']),
    amountCents: billingAmountToCents(json['amount']),
    currency: requiredBillingString(json, 'currency'),
    status: PaymentStatus.fromJson(json['status']),
    resultReference: optionalBillingString(json['resultReference']),
    createdAt: requiredBillingDate(json, 'createdAt'),
    approvedAt: optionalBillingDate(json['approvedAt']),
  );
}
