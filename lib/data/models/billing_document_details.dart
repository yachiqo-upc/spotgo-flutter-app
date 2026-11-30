import 'additional_charge.dart';
import 'billing_document.dart';
import 'digital_payment.dart';
import 'payment_token.dart';
import 'refund.dart';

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
