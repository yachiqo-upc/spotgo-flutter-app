import '../models/additional_charge.dart';
import '../models/billing_document.dart';
import '../models/digital_payment.dart';
import '../models/payment_token.dart';
import '../models/subscription.dart';

/// Billing data available to the PARKING_ADMIN role.
///
/// Reads in this scope are built from DOC-01, PAY-01/02, TOK-01, REF-01,
/// CHG-01 and BAL-01. PAY-03, PAY-04 and PAY-06 are driver-only operations
/// and are intentionally not part of this contract.
abstract interface class BillingRepository {
  Future<List<PaymentToken>> listTokens();

  Future<List<DigitalPayment>> listPayments();

  Future<List<SubscriptionPlan>> listPlans();

  Future<List<Subscription>> listSubscriptions();

  Future<List<AdditionalCharge>> listCharges();

  Future<List<OutstandingBalance>> listBalances();

  Future<BillingQuote> quote(String planCode);

  Future<void> cancel(String subscriptionId);

  Future<DigitalPayment> getPayment(String paymentId);

  Future<void> process(String paymentId);

  Future<void> reconcile(String paymentId);

  /// Own ADMIN-approved payments with registered documents, newest first.
  ///
  /// GET /digital-payments is already scoped to this admin's subscription
  /// and parking-spot proration payments; it does not include driver receipts.
  Future<List<BillingDocumentEntry>> listDocuments();

  /// Returns null when DOC-01 has no document for [paymentId] (HTTP 404).
  Future<BillingDocumentDetails?> documentDetails(String paymentId);
}

class BillingException implements Exception {
  const BillingException(this.status, this.message);

  final int status;
  final String message;

  @override
  String toString() => 'BillingException($status): $message';
}
