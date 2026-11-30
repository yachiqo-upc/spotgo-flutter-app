import 'billing_types.dart';

class AdditionalCharge {
  const AdditionalCharge({
    required this.chargeId,
    required this.reservationId,
    required this.paymentId,
    required this.amountCents,
    required this.reason,
    required this.status,
    required this.createdAt,
  });

  final String chargeId;
  final String reservationId;
  final String? paymentId;
  final int amountCents;
  final String reason;
  final AdditionalChargeStatus status;
  final DateTime createdAt;

  factory AdditionalCharge.fromJson(Map<String, dynamic> json) =>
      AdditionalCharge(
        chargeId: requiredBillingString(json, 'chargeId'),
        reservationId: requiredBillingString(json, 'reservationId'),
        paymentId: optionalBillingString(json['paymentId']),
        amountCents: billingAmountToCents(json['amount']),
        reason: requiredBillingString(json, 'reason'),
        status: AdditionalChargeStatus.fromJson(json['status']),
        createdAt: requiredBillingDate(json, 'createdAt'),
      );
}

class OutstandingBalance {
  const OutstandingBalance({
    required this.balanceId,
    required this.chargeId,
    required this.amountCents,
    required this.currency,
    required this.status,
    required this.dueAt,
    required this.createdAt,
  });

  final String balanceId;
  final String chargeId;
  final int amountCents;
  final String currency;
  final BalanceStatus status;
  final DateTime? dueAt;
  final DateTime createdAt;

  factory OutstandingBalance.fromJson(Map<String, dynamic> json) =>
      OutstandingBalance(
        balanceId: requiredBillingString(json, 'balanceId'),
        chargeId: requiredBillingString(json, 'chargeId'),
        amountCents: billingAmountToCents(json['amount']),
        currency: requiredBillingString(json, 'currency'),
        status: BalanceStatus.fromJson(json['status']),
        dueAt: optionalBillingDate(json['dueAt']),
        createdAt: requiredBillingDate(json, 'createdAt'),
      );
}
