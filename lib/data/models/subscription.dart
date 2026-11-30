import 'billing_types.dart';

class SubscriptionPlan {
  const SubscriptionPlan({
    required this.code,
    required this.audience,
    required this.billingPeriodMonths,
    required this.priceCents,
    required this.discountPercent,
  });

  final String code;
  final String audience;
  final int billingPeriodMonths;
  final int priceCents;
  final int discountPercent;

  factory SubscriptionPlan.fromJson(Map<String, dynamic> json) {
    final period = json['billingPeriodMonths'] ?? json['billing_period_months'];
    final discount = json['discountPercent'] ?? json['discount_percent'];
    if (period is! num || discount is! num) {
      throw const FormatException('Missing numeric subscription plan fields.');
    }
    return SubscriptionPlan(
      code: requiredBillingString(json, 'code'),
      audience: requiredBillingString(json, 'audience'),
      billingPeriodMonths: period.toInt(),
      priceCents: billingAmountToCents(json['price']),
      discountPercent: discount.toInt(),
    );
  }
}

class Subscription {
  const Subscription({
    required this.subscriptionId,
    required this.paymentId,
    required this.planCode,
    required this.plan,
    required this.startAt,
    required this.endAt,
    required this.status,
  });

  final String subscriptionId;
  final String paymentId;
  final String planCode;
  final Map<String, dynamic> plan;
  final DateTime startAt;
  final DateTime? endAt;
  final SubscriptionStatus status;

  factory Subscription.fromJson(Map<String, dynamic> json) {
    final planJson = json['plan'];
    final plan = planJson is Map<String, dynamic>
        ? Map<String, dynamic>.unmodifiable(planJson)
        : const <String, dynamic>{};
    return Subscription(
      subscriptionId: requiredBillingString(json, 'subscriptionId'),
      paymentId: requiredBillingString(json, 'paymentId'),
      planCode:
          optionalBillingString(json['planCode']) ??
          optionalBillingString(plan['code']) ??
          '',
      plan: plan,
      startAt: requiredBillingDate(json, 'startAt'),
      endAt: optionalBillingDate(json['endAt']),
      status: SubscriptionStatus.fromJson(json['status']),
    );
  }
}

class BillingQuote {
  const BillingQuote({
    required this.planCode,
    required this.priceCents,
    required this.currency,
    required this.parkingSpotCount,
  });

  final String planCode;
  final int priceCents;
  final String currency;
  final int parkingSpotCount;

  factory BillingQuote.fromJson(
    Map<String, dynamic> json, {
    required String planCode,
  }) => BillingQuote(
    planCode: planCode,
    priceCents: billingAmountToCents(json['price']),
    currency: optionalBillingString(json['currency']) ?? 'PEN',
    parkingSpotCount: _spotCount(json),
  );

  static int _spotCount(Map<String, dynamic> json) {
    final value = json['parkingSpotCount'] ?? json['parking_spot_count'];
    if (value is num && value.isFinite) return value.toInt();
    throw const FormatException(
      'Missing numeric billing field "parkingSpotCount".',
    );
  }
}
