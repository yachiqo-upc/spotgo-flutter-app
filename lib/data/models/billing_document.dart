import 'billing_types.dart';
import 'digital_payment.dart';
import 'payment_token.dart';
import 'refund.dart';
import 'additional_charge.dart';

class BillingDocument {
  const BillingDocument({
    required this.documentId,
    required this.paymentId,
    required this.documentType,
    required this.documentNumber,
    required this.series,
    required this.issuedAt,
    required this.status,
  });

  final String documentId;
  final String paymentId;
  final BillingDocumentType documentType;
  final String documentNumber;
  final String series;
  final DateTime issuedAt;
  final String status;

  String get reference => '$series-$documentNumber';

  factory BillingDocument.fromJson(Map<String, dynamic> json) =>
      BillingDocument(
        documentId: requiredBillingString(json, 'documentId'),
        paymentId: requiredBillingString(json, 'paymentId'),
        documentType: BillingDocumentType.fromJson(json['documentType']),
        documentNumber: requiredBillingString(json, 'documentNumber'),
        series: requiredBillingString(json, 'series'),
        issuedAt: requiredBillingDate(json, 'issuedAt'),
        status: requiredBillingString(json, 'status'),
      );
}

class BillingDocumentEntry {
  const BillingDocumentEntry({required this.document, required this.payment});

  final BillingDocument document;
  final DigitalPayment payment;
}

class BillingDocumentDetails {
  const BillingDocumentDetails({
    required this.document,
    required this.payment,
    required this.paymentMethod,
    required this.refunds,
    required this.charges,
    required this.balances,
  });

  final BillingDocument document;
  final DigitalPayment payment;
  final PaymentToken? paymentMethod;
  final List<Refund> refunds;
  final List<AdditionalCharge> charges;
  final List<OutstandingBalance> balances;
}
