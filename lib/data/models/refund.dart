import 'billing_types.dart';

class Refund {
  const Refund({
    required this.refundId,
    required this.paymentId,
    required this.amountCents,
    required this.currency,
    required this.status,
    required this.createdAt,
  });

  final String refundId;
  final String paymentId;
  final int amountCents;
  final String currency;
  final RefundStatus status;
  final DateTime createdAt;

  factory Refund.fromJson(Map<String, dynamic> json) => Refund(
    refundId: requiredBillingString(json, 'refundId'),
    paymentId: requiredBillingString(json, 'paymentId'),
    amountCents: billingAmountToCents(json['amount']),
    currency: requiredBillingString(json, 'currency'),
    status: RefundStatus.fromJson(json['status']),
    createdAt: requiredBillingDate(json, 'createdAt'),
  );
}
