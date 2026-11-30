import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spotgo_mobile_app/app/app_scope.dart';
import 'package:spotgo_mobile_app/app/spotgo_admin_app.dart';
import 'package:spotgo_mobile_app/core/api/role_guard.dart';
import 'package:spotgo_mobile_app/data/mock/mock_auth_repository.dart';
import 'package:spotgo_mobile_app/data/mock/mock_parking_repository.dart';
import 'package:spotgo_mobile_app/data/models/billing_document_details.dart';
import 'package:spotgo_mobile_app/data/models/billing_types.dart';
import 'package:spotgo_mobile_app/data/models/digital_payment.dart';
import 'package:spotgo_mobile_app/data/remote/remote_billing_repository.dart';
import 'package:spotgo_mobile_app/data/remote/session_storage.dart';
import 'package:spotgo_mobile_app/data/remote/spotgo_api.dart';
import 'package:spotgo_mobile_app/data/repositories/billing_repository.dart';
import 'package:spotgo_mobile_app/state/billing_controller.dart';

void main() {
  group('remote billing documents', () {
    test(
      'lists only approved documents newest first and skips missing ones',
      () async {
        final api = _FakeBillingApi()
          ..lists['/digital-payments'] = [
            _paymentJson('older', 'APPROVED', '2026-11-01T10:00:00Z'),
            _paymentJson('pending', 'PENDING', '2026-11-04T10:00:00Z'),
            _paymentJson('newer', 'APPROVED', '2026-11-03T10:00:00Z'),
            _paymentJson('missing', 'APPROVED', '2026-11-02T10:00:00Z'),
            _paymentJson('latest', 'APPROVED', '2026-11-04T10:00:00Z'),
            _paymentJson('approved-5', 'APPROVED', '2026-10-30T10:00:00Z'),
            _paymentJson('approved-6', 'APPROVED', '2026-10-29T10:00:00Z'),
          ];
        for (final id in [
          'older',
          'newer',
          'latest',
          'approved-5',
          'approved-6',
        ]) {
          api.objects['/billing-documents?paymentId=$id'] = _documentJson(
            'doc-$id',
            id,
          );
        }
        api.objectErrors['/billing-documents?paymentId=missing'] =
            const ApiException(404, 'Billing document not found.');
        addTearDown(api.dispose);

        final BillingRepository repository = RemoteBillingRepository(api);
        final entries = await repository.listDocuments();

        expect(entries.map((entry) => entry.payment.paymentId), [
          'latest',
          'newer',
          'older',
          'approved-5',
          'approved-6',
        ]);
        expect(api.documentLookups, [
          'latest',
          'newer',
          'missing',
          'older',
          'approved-5',
          'approved-6',
        ]);
        expect(api.maxConcurrentDocumentLookups, lessThanOrEqualTo(4));
        expect(
          entries.every(
            (entry) => entry.payment.status == PaymentStatus.approved,
          ),
          isTrue,
        );
      },
    );

    test('returns null when the payment has no registered document', () async {
      final api = _FakeBillingApi()
        ..objects['/digital-payments/payment-1'] = _paymentJson(
          'payment-1',
          'APPROVED',
          '2026-11-03T10:00:00Z',
        )
        ..objectErrors['/billing-documents?paymentId=payment-1'] =
            const ApiException(404, 'Billing document not found.');
      addTearDown(api.dispose);

      expect(
        await RemoteBillingRepository(api).documentDetails('payment-1'),
        isNull,
      );
    });

    test('propagates document lookup failures other than 404', () async {
      final api = _FakeBillingApi()
        ..lists['/digital-payments'] = [
          _paymentJson('payment-1', 'APPROVED', '2026-11-03T10:00:00Z'),
        ]
        ..objectErrors['/billing-documents?paymentId=payment-1'] =
            const ApiException(503, 'Billing is unavailable.');
      addTearDown(api.dispose);

      await expectLater(
        RemoteBillingRepository(api).listDocuments(),
        throwsA(
          isA<BillingException>()
              .having((error) => error.status, 'status', 503)
              .having(
                (error) => error.message,
                'message',
                'Billing is unavailable.',
              ),
        ),
      );
    });

    test('details resolve the payment token and filter charges and balances by link', () async {
      final api = _detailsApi(
        paymentId: 'payment-1',
        operationType: 'ADDITIONAL_CHARGE',
        charges: [
          _chargeJson('charge-linked', 'payment-1'),
          _chargeJson('charge-other-payment', 'payment-2'),
          _chargeJson('charge-no-payment', null),
        ],
        balances: [
          _balanceJson('balance-linked', 'charge-linked'),
          _balanceJson('balance-other', 'charge-other-payment'),
        ],
      );
      addTearDown(api.dispose);

      final BillingRepository repository = RemoteBillingRepository(api);
      final details = await repository.documentDetails('payment-1');

      expect(details, isA<BillingDocumentDetails>());
      expect(details!.paymentMethod?.tokenId, 'token-1');
      expect(details.paymentMethod?.brand, 'VISA');
      expect(details.refunds, hasLength(1));
      expect(details.refunds.single.amountCents, 275);
      expect(details.charges.map((charge) => charge.chargeId), [
        'charge-linked',
      ]);
      expect(details.balances.map((balance) => balance.balanceId), [
        'balance-linked',
      ]);
      expect(details.payment.amountCents, 1600);
    });

    test(
      'subscription payment details have no linked charges or balances',
      () async {
        final api = _detailsApi(
          paymentId: 'subscription-payment',
          operationType: 'SUBSCRIPTION',
          charges: [_chargeJson('unrelated-charge', 'different-payment')],
          balances: [_balanceJson('unrelated-balance', 'unrelated-charge')],
        );
        addTearDown(api.dispose);

        final details = await RemoteBillingRepository(api)
            .documentDetails('subscription-payment');

        expect(details, isNotNull);
        expect(details!.charges, isEmpty);
        expect(details.balances, isEmpty);
      },
    );
  });

  group('billing controller', () {
    test(
      'waitForPayment returns approved and rejected terminal states',
      () async {
        final approvedController = BillingController(
          repository: _FakeBillingRepository(
            paymentSequence: [_payment('approved', PaymentStatus.approved)],
          ),
        );
        final rejectedController = BillingController(
          repository: _FakeBillingRepository(
            paymentSequence: [_payment('rejected', PaymentStatus.rejected)],
          ),
        );
        final cancelledController = BillingController(
          repository: _FakeBillingRepository(
            paymentSequence: [_payment('cancelled', PaymentStatus.cancelled)],
          ),
        );
        addTearDown(approvedController.dispose);
        addTearDown(rejectedController.dispose);
        addTearDown(cancelledController.dispose);

        expect(
          (await approvedController.waitForPayment('approved')).status,
          PaymentStatus.approved,
        );
        expect(
          (await rejectedController.waitForPayment('rejected')).status,
          PaymentStatus.rejected,
        );
        expect(
          (await cancelledController.waitForPayment('cancelled')).status,
          PaymentStatus.cancelled,
        );
      },
    );

    test(
      'reconciles once after timeout and accepts a still-pending result',
      () async {
        final repository = _FakeBillingRepository(
          paymentSequence: [
            _payment('pending', PaymentStatus.pending),
            _payment('pending', PaymentStatus.pending),
          ],
        );
        final controller = BillingController(repository: repository);
        addTearDown(controller.dispose);

        final result = await controller.waitForPayment(
          'pending',
          interval: Duration.zero,
          timeout: Duration.zero,
        );

        expect(result.status, PaymentStatus.pending);
        expect(repository.reconcileCalls, 1);
        expect(repository.paymentReads, 2);
      },
    );

    test(
      'turns the profile 404 into needsProfile rather than a generic error',
      () async {
        final controller = BillingController(
          repository: _FakeBillingRepository(
            documentsError: const BillingException(
              'Create your profile first.',
              status: 404,
            ),
          ),
        );
        addTearDown(controller.dispose);

        await controller.loadDocuments();

        expect(controller.needsProfile, isTrue);
        expect(controller.error, 'Create your profile first.');
        expect(controller.documents, isNull);
      },
    );

    test('caches document details including an absent document', () async {
      final repository = _FakeBillingRepository();
      final controller = BillingController(repository: repository);
      addTearDown(controller.dispose);

      expect(await controller.documentDetails('no-document'), isNull);
      expect(await controller.documentDetails('no-document'), isNull);
      expect(repository.documentDetailsCalls, 1);
    });
  });

  test('RoleGuard allows the PARKING_ADMIN billing reads', () {
    for (final path in [
      '/billing-documents',
      '/digital-payments',
      '/digital-payments/payment-1',
      '/payment-tokens',
      '/refunds',
      '/additional-charges',
      '/outstanding-balances',
    ]) {
      expect(
        () => RoleGuard.ensureCanCall('GET', path),
        returnsNormally,
        reason: 'GET $path must be available to PARKING_ADMIN',
      );
    }
  });

  testWidgets('SpotGoAdminApp uses its supplied remote API for billing', (
    tester,
  ) async {
    final api = _FakeBillingApi();
    addTearDown(api.dispose);
    await tester.pumpWidget(
      SpotGoAdminApp(
        authRepository: MockAuthRepository(latency: Duration.zero),
        parkingRepository: MockParkingRepository(latency: Duration.zero),
        billingApi: api,
        liveRefreshInterval: null,
      ),
    );

    final scope = tester.widget<AppScope>(find.byType(AppScope));
    await scope.billing.loadDocuments();

    expect(api.listCalls, contains('/digital-payments'));
    await tester.pumpWidget(const SizedBox());
  });

  test(
    'new billing production code contains no driver-only payment routes',
    () async {
      const productionFiles = [
        'lib/data/remote/remote_billing_repository.dart',
        'lib/data/repositories/billing_repository.dart',
        'lib/state/billing_controller.dart',
        'lib/app/spotgo_admin_app.dart',
        'lib/main.dart',
      ];
      final forbiddenFragments = [
        '/digital-payments/reservations/',
        '/digital-payments/reservation-changes/',
        '/digital-payments/additional-charges/',
        '/receipt/email',
      ];

      for (final path in productionFiles) {
        final source = await File(path).readAsString();
        for (final fragment in forbiddenFragments) {
          expect(
            source,
            isNot(contains(fragment)),
            reason: '$path must not call driver-only route $fragment',
          );
        }
      }
    },
  );

  test('concurrent 401 responses trigger only one token refresh', () async {
    final baseUrl = Uri.parse('https://spotgo.test');
    final adapter = _ConcurrentRefreshAdapter();
    final dio = Dio(
      BaseOptions(baseUrl: baseUrl.resolve('/api/v1/').toString()),
    )..httpClientAdapter = adapter;
    final api = SpotGoApi(
      baseUrl,
      dio: dio,
      sessionStorage: MemorySessionStorage(),
    );
    addTearDown(api.dispose);
    await api.setSession({
      'accessToken': 'expired-access',
      'refreshToken': 'refresh-token',
      'role': 'PARKING_ADMIN',
    });

    final results = await Future.wait([
      for (var index = 0; index < 6; index++)
        api.object('/billing-data/$index'),
    ]);

    expect(results, hasLength(6));
    expect(adapter.refreshRequests, 1);
    expect(adapter.initialUnauthorizedRequests, 6);
  });
}

class _FakeBillingApi extends SpotGoApi {
  _FakeBillingApi()
    : super(
        Uri.parse('https://spotgo.test'),
        sessionStorage: MemorySessionStorage(),
      );

  final Map<String, List<Json>> lists = {};
  final Map<String, Json> objects = {};
  final Map<String, ApiException> objectErrors = {};
  final List<String> listCalls = [];
  final List<String> documentLookups = [];
  int _activeDocumentLookups = 0;
  int maxConcurrentDocumentLookups = 0;

  @override
  Future<List<Json>> list(String path, [Map<String, String>? query]) async {
    listCalls.add(path);
    return lists[path] ?? const [];
  }

  @override
  Future<Json> object(
    String path, {
    String method = 'GET',
    Json? body,
    Map<String, String>? query,
    bool auth = true,
  }) async {
    final key = query == null || query.isEmpty
        ? path
        : '$path?${query.entries.map((entry) => '${entry.key}=${entry.value}').join('&')}';
    final isDocumentLookup = path == '/billing-documents';
    if (isDocumentLookup) {
      final paymentId = query?['paymentId'] ?? '';
      documentLookups.add(paymentId);
      _activeDocumentLookups++;
      if (_activeDocumentLookups > maxConcurrentDocumentLookups) {
        maxConcurrentDocumentLookups = _activeDocumentLookups;
      }
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    try {
      final error = objectErrors[key];
      if (error != null) throw error;
      final result = objects[key] ?? objects[path];
      if (result == null) throw const ApiException(404, 'Not found.');
      return result;
    } finally {
      if (isDocumentLookup) _activeDocumentLookups--;
    }
  }
}

class _FakeBillingRepository
    implements BillingRepository, BillingDocumentsRepository {
  _FakeBillingRepository({
    this.documentsError,
    this.paymentSequence = const [],
  });

  final BillingException? documentsError;
  final List<DigitalPayment> paymentSequence;
  int reconcileCalls = 0;
  int paymentReads = 0;
  int documentDetailsCalls = 0;

  @override
  Future<List<BillingDocumentEntry>> listDocuments() async {
    final error = documentsError;
    if (error != null) throw error;
    return const [];
  }

  @override
  Future<BillingDocumentDetails?> documentDetails(String paymentId) async {
    documentDetailsCalls++;
    return null;
  }

  @override
  Future<DigitalPayment> getPayment(String paymentId) async {
    if (paymentSequence.isEmpty) {
      throw StateError('No fake payment configured.');
    }
    final index = paymentReads++;
    return paymentSequence[index.clamp(0, paymentSequence.length - 1)];
  }

  @override
  Future<DigitalPayment> reconcilePayment(String paymentId) async {
    reconcileCalls++;
    return paymentSequence.last;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ConcurrentRefreshAdapter implements HttpClientAdapter {
  int refreshRequests = 0;
  int initialUnauthorizedRequests = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.uri.path.endsWith('/authentication/refresh')) {
      refreshRequests++;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      return _jsonResponse({
        'accessToken': 'fresh-access',
        'refreshToken': 'fresh-refresh',
        'role': 'PARKING_ADMIN',
      }, 200);
    }

    if (options.headers['Authorization'] == 'Bearer fresh-access') {
      return _jsonResponse({'ok': true}, 200);
    }

    initialUnauthorizedRequests++;
    await Future<void>.delayed(const Duration(milliseconds: 10));
    return _jsonResponse({'message': 'Unauthorized'}, 401);
  }

  @override
  void close({bool force = false}) {}

  ResponseBody _jsonResponse(Map<String, dynamic> body, int status) =>
      ResponseBody.fromString(
        jsonEncode(body),
        status,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
}

_FakeBillingApi _detailsApi({
  required String paymentId,
  required String operationType,
  required List<Json> charges,
  required List<Json> balances,
}) {
  final api = _FakeBillingApi()
    ..objects['/digital-payments/$paymentId'] = _paymentJson(
      paymentId,
      'APPROVED',
      '2026-11-03T10:00:00Z',
      operationType: operationType,
      tokenId: 'token-1',
    )
    ..objects['/billing-documents?paymentId=$paymentId'] = _documentJson(
      'doc-$paymentId',
      paymentId,
    )
    ..lists['/payment-tokens'] = [_tokenJson()]
    ..lists['/refunds'] = [_refundJson(paymentId)]
    ..lists['/additional-charges'] = charges
    ..lists['/outstanding-balances'] = balances;
  return api;
}

Json _paymentJson(
  String id,
  String status,
  String createdAt, {
  String operationType = 'SUBSCRIPTION',
  String? tokenId,
}) => {
  'paymentId': id,
  'tokenId': tokenId,
  'profileId': 'profile-admin',
  'operationType': operationType,
  'amount': 16.0,
  'currency': 'PEN',
  'status': status,
  'idempotencyKey': 'idempotency-$id',
  'requestHash': 'hash-$id',
  'firstSeenAt': createdAt,
  'lastSeenAt': createdAt,
  'createdAt': createdAt,
};

Json _documentJson(String id, String paymentId) => {
  'documentId': id,
  'paymentId': paymentId,
  'documentType': 'ELECTRONIC_RECEIPT',
  'documentNumber': id,
  'series': 'R001',
  'issuedAt': '2026-11-03T10:00:00Z',
  'status': 'ISSUED',
};

Json _tokenJson() => {
  'tokenId': 'token-1',
  'brand': 'VISA',
  'lastFour': '4242',
  'expirationMonth': 12,
  'expirationYear': 2030,
  'isDefault': true,
  'status': 'ACTIVE',
  'createdAt': '2026-10-01T00:00:00Z',
};

Json _refundJson(String paymentId) => {
  'refundId': 'refund-1',
  'paymentId': paymentId,
  'amount': 2.75,
  'status': 'COMPLETED',
};

Json _chargeJson(String id, String? paymentId) => {
  'chargeId': id,
  'reservationId': 'reservation-$id',
  'paymentId': paymentId,
  'amount': 3.25,
  'reason': 'Overstay',
  'createdAt': '2026-11-03T10:00:00Z',
  'status': 'PENDING',
};

Json _balanceJson(String id, String chargeId) => {
  'balanceId': id,
  'chargeId': chargeId,
  'amount': 3.25,
  'dueAt': '2026-11-04T10:00:00Z',
  'createdAt': '2026-11-03T10:00:00Z',
  'status': 'OPEN',
};

DigitalPayment _payment(String id, PaymentStatus status) {
  final now = DateTime.utc(2026, 11, 3);
  return DigitalPayment(
    paymentId: id,
    profileId: 'profile-admin',
    operationType: PaymentOperationType.subscription,
    amountCents: 1600,
    currency: 'PEN',
    status: status,
    idempotencyKey: 'key-$id',
    requestHash: 'hash-$id',
    firstSeenAt: now,
    lastSeenAt: now,
    createdAt: now,
  );
}
