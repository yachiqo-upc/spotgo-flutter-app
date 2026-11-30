import '../models/additional_charge.dart';
import '../models/billing_document.dart';
import '../models/billing_types.dart';
import '../models/digital_payment.dart';
import '../models/payment_token.dart';
import '../models/refund.dart';
import '../models/subscription.dart';
import '../repositories/billing_repository.dart';
import 'spotgo_api.dart';

class RemoteBillingRepository implements BillingRepository {
  RemoteBillingRepository(this.api);

  static const _profileRequiredMessage = 'Create your profile first.';

  final SpotGoApi api;

  @override
  Future<List<PaymentToken>> listTokens() => _guard(() async {
    final rows = await api.list('/payment-tokens');
    return rows.map(PaymentToken.fromJson).toList();
  });

  @override
  Future<List<DigitalPayment>> listPayments() => _guard(() async {
    final rows = await api.list('/digital-payments');
    return rows.map(DigitalPayment.fromJson).toList();
  });

  @override
  Future<List<SubscriptionPlan>> listPlans() => _guard(() async {
    final rows = await api.list('/subscriptions/plans');
    return rows
        .where((row) => row['audience'] == 'PARKING_ADMIN')
        .map(SubscriptionPlan.fromJson)
        .toList();
  });

  @override
  Future<List<Subscription>> listSubscriptions() => _guard(() async {
    final rows = await api.list('/subscriptions');
    return rows.map(Subscription.fromJson).toList();
  });

  @override
  Future<List<AdditionalCharge>> listCharges() => _guard(() async {
    final rows = await api.list('/additional-charges');
    return rows.map(AdditionalCharge.fromJson).toList();
  });

  @override
  Future<List<OutstandingBalance>> listBalances() => _guard(() async {
    final rows = await api.list('/outstanding-balances');
    return rows.map(OutstandingBalance.fromJson).toList();
  });

  @override
  Future<BillingQuote> quote(String planCode) => _guard(() async {
    final result = await api.object('/subscriptions/plans/$planCode/quote');
    return BillingQuote.fromJson(result, planCode: planCode);
  });

  @override
  Future<void> cancel(String subscriptionId) => _guard(() async {
    await api.object(
      '/subscriptions/$subscriptionId/cancel',
      method: 'POST',
      body: const {},
    );
  });

  @override
  Future<DigitalPayment> getPayment(String paymentId) => _guard(() async {
    final result = await api.object('/digital-payments/$paymentId');
    return DigitalPayment.fromJson(result);
  });

  @override
  Future<void> process(String paymentId) => _guard(() async {
    await api.object(
      '/digital-payments/$paymentId/process',
      method: 'POST',
      body: const {},
    );
  });

  @override
  Future<void> reconcile(String paymentId) => _guard(() async {
    await api.object(
      '/digital-payments/$paymentId/reconcile',
      method: 'POST',
      body: const {},
    );
  });

  @override
  Future<List<BillingDocumentEntry>> listDocuments() async {
    final payments =
        (await listPayments())
            .where((payment) => payment.status == PaymentStatus.approved)
            .toList()
          ..sort((left, right) => right.createdAt.compareTo(left.createdAt));

    final entries = <BillingDocumentEntry>[];
    for (var start = 0; start < payments.length; start += 4) {
      final batch = payments.skip(start).take(4);
      final documents = await Future.wait(
        batch.map((payment) => documentForPayment(payment.paymentId)),
      );
      var index = 0;
      for (final payment in batch) {
        final document = documents[index++];
        if (document != null) {
          entries.add(
            BillingDocumentEntry(document: document, payment: payment),
          );
        }
      }
    }
    return entries;
  }

  Future<BillingDocument?> documentForPayment(String paymentId) async {
    try {
      final result = await _guard(
        () =>
            api.request('/billing-documents', query: {'paymentId': paymentId}),
      );
      if (result is! Map<String, dynamic>) {
        throw const FormatException('Expected a billing document object.');
      }
      return BillingDocument.fromJson(result);
    } on BillingException catch (error) {
      if (error.status == 404 &&
          error.message.trim() != _profileRequiredMessage) {
        return null;
      }
      rethrow;
    }
  }

  @override
  Future<BillingDocumentDetails?> documentDetails(String paymentId) async {
    final payment = await getPayment(paymentId);
    final document = await documentForPayment(paymentId);
    if (document == null) return null;

    // Future.wait instead of a record `.wait`: record waits wrap failures in
    // ParallelWaitError, which would hide the profile-required BillingException.
    final data = await Future.wait<Object?>([
      listTokens(),
      _listRefunds(paymentId),
      listCharges(),
      listBalances(),
    ]);
    final tokens = data[0]! as List<PaymentToken>;
    final refunds = data[1]! as List<Refund>;
    final charges = (data[2]! as List<AdditionalCharge>)
        .where((charge) => charge.paymentId == payment.paymentId)
        .toList();
    final chargeIds = charges.map((charge) => charge.chargeId).toSet();
    final balances = (data[3]! as List<OutstandingBalance>)
        .where((balance) => chargeIds.contains(balance.chargeId))
        .toList();

    return BillingDocumentDetails(
      document: document,
      payment: payment,
      paymentMethod: payment.tokenId == null
          ? null
          : tokens
                .where((token) => token.tokenId == payment.tokenId)
                .firstOrNull,
      refunds: refunds,
      charges: charges,
      balances: balances,
    );
  }

  Future<List<Refund>> _listRefunds(String paymentId) => _guard(() async {
    final rows = await api.list('/refunds', {'paymentId': paymentId});
    return rows.map(Refund.fromJson).toList();
  });

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on ApiException catch (error) {
      throw BillingException(error.status, error.message);
    }
  }
}
