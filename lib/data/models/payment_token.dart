import 'billing_types.dart';

class PaymentToken {
  const PaymentToken({
    required this.tokenId,
    required this.brand,
    required this.lastFour,
    required this.expirationMonth,
    required this.expirationYear,
    required this.isDefault,
    required this.status,
  });

  final String tokenId;
  final String brand;
  final String lastFour;
  final int expirationMonth;
  final int expirationYear;
  final bool isDefault;
  final PaymentTokenStatus status;

  String get label => '$brand •••• $lastFour';

  factory PaymentToken.fromJson(Map<String, dynamic> json) => PaymentToken(
    tokenId: requiredBillingString(json, 'tokenId'),
    brand: requiredBillingString(json, 'brand'),
    lastFour: requiredBillingString(json, 'lastFour'),
    expirationMonth: requiredBillingInt(json, 'expirationMonth'),
    expirationYear: requiredBillingInt(json, 'expirationYear'),
    isDefault: json['isDefault'] == true,
    status: PaymentTokenStatus.fromJson(json['status']),
  );
}
