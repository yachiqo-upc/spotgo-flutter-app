import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/models/additional_charge.dart';
import '../data/models/billing_document.dart';
import '../data/models/billing_types.dart';
import '../data/models/digital_payment.dart';
import '../data/models/payment_token.dart';
import '../data/models/subscription.dart';
import '../data/repositories/billing_repository.dart';

class BillingController extends ChangeNotifier {
  BillingController(
    this._repository, {
    this.pollInterval = const Duration(seconds: 1),
    this.paymentTimeout = const Duration(seconds: 30),
  });

  static const _profileRequiredMessage = 'Create your profile first.';

  final BillingRepository _repository;
  final Duration pollInterval;
  final Duration paymentTimeout;
  bool _disposed = false;
  Future<void>? _refreshInFlight;
  final Map<String, DigitalPayment> _paymentsById = {};
  final Map<String, BillingDocumentDetails?> _documentDetailsByPaymentId = {};

  bool loading = false;
  bool needsProfile = false;
  String? error;
  List<PaymentToken> tokens = const [];
  List<DigitalPayment> payments = const [];
  List<SubscriptionPlan> plans = const [];
  List<Subscription> subscriptions = const [];
  List<AdditionalCharge> charges = const [];
  List<OutstandingBalance> balances = const [];
  List<BillingDocumentEntry>? documents;

  Future<void> load() async {
    loading = true;
    needsProfile = false;
    error = null;
    _notify();
    try {
      await _fetchAll();
    } catch (failure) {
      _recordFailure(failure);
    } finally {
      loading = false;
      _notify();
    }
  }

  Future<void> refresh() => _refreshInFlight ??= _refresh().whenComplete(
    () => _refreshInFlight = null,
  );

  Future<void> _refresh() async {
    try {
      await _fetchAll();
      needsProfile = false;
      error = null;
    } catch (failure) {
      _recordFailure(failure);
    }
    _notify();
  }

  Future<void> _fetchAll() async {
    // Future.wait instead of a record `.wait`: record waits wrap failures in
    // ParallelWaitError, which would hide the profile-required BillingException.
    final result = await Future.wait<Object?>([
      _repository.listTokens(),
      _repository.listPayments(),
      _repository.listPlans(),
      _repository.listSubscriptions(),
      _repository.listCharges(),
      _repository.listBalances(),
    ]);
    tokens = result[0] as List<PaymentToken>;
    payments = result[1] as List<DigitalPayment>;
    plans = result[2] as List<SubscriptionPlan>;
    subscriptions = result[3] as List<Subscription>;
    charges = result[4] as List<AdditionalCharge>;
    balances = result[5] as List<OutstandingBalance>;
    for (final payment in payments) {
      _paymentsById[payment.paymentId] = payment;
    }
  }

  Future<void> loadDocuments() async {
    loading = true;
    error = null;
    needsProfile = false;
    _notify();
    try {
      documents = await _repository.listDocuments();
      for (final entry in documents!) {
        _paymentsById[entry.payment.paymentId] = entry.payment;
      }
    } catch (failure) {
      _recordFailure(failure);
    } finally {
      loading = false;
      _notify();
    }
  }

  Future<BillingDocumentDetails?> documentDetails(String paymentId) async {
    if (_documentDetailsByPaymentId.containsKey(paymentId)) {
      return _documentDetailsByPaymentId[paymentId];
    }
    try {
      final details = await _repository.documentDetails(paymentId);
      _documentDetailsByPaymentId[paymentId] = details;
      if (details != null) {
        _paymentsById[paymentId] = details.payment;
      }
      error = null;
      needsProfile = false;
      _notify();
      return details;
    } catch (failure) {
      _recordFailure(failure);
      _notify();
      return null;
    }
  }

  Future<BillingDocument?> documentFor(String paymentId) async =>
      (await documentDetails(paymentId))?.document;

  Future<DigitalPayment> paymentById(
    String paymentId, {
    bool forceRefresh = false,
  }) async {
    final cached = _paymentsById[paymentId];
    if (cached != null && !forceRefresh) return cached;
    try {
      final payment = await _repository.getPayment(paymentId);
      _paymentsById[paymentId] = payment;
      error = null;
      needsProfile = false;
      _notify();
      return payment;
    } catch (failure) {
      _recordFailure(failure);
      _notify();
      rethrow;
    }
  }

  Future<BillingQuote> quote(String planCode) async {
    try {
      final result = await _repository.quote(planCode);
      error = null;
      needsProfile = false;
      _notify();
      return result;
    } catch (failure) {
      _recordFailure(failure);
      _notify();
      rethrow;
    }
  }

  Future<void> cancel(String subscriptionId) async {
    try {
      await _repository.cancel(subscriptionId);
      await refresh();
    } catch (failure) {
      _recordFailure(failure);
      _notify();
      rethrow;
    }
  }

  Future<DigitalPayment> process(String paymentId) async {
    try {
      await _repository.process(paymentId);
      return await waitForPayment(paymentId);
    } catch (failure) {
      _recordFailure(failure);
      _notify();
      rethrow;
    }
  }

  Future<DigitalPayment> waitForPayment(String paymentId) async {
    final timer = Stopwatch()..start();
    try {
      var payment = await paymentById(paymentId, forceRefresh: true);
      while (!payment.status.isFinal) {
        if (timer.elapsed >= paymentTimeout) {
          if (payment.status == PaymentStatus.pending ||
              payment.status == PaymentStatus.reconciliationRequired) {
            await _repository.reconcile(paymentId);
            payment = await paymentById(paymentId, forceRefresh: true);
          }
          break;
        }
        await Future<void>.delayed(pollInterval);
        payment = await paymentById(paymentId, forceRefresh: true);
      }
      return payment;
    } catch (failure) {
      _recordFailure(failure);
      _notify();
      rethrow;
    }
  }

  void _recordFailure(Object failure) {
    if (failure is BillingException &&
        failure.status == 404 &&
        failure.message.trim() == _profileRequiredMessage) {
      needsProfile = true;
      error = null;
      return;
    }
    needsProfile = false;
    error = failure is BillingException ? failure.message : failure.toString();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
