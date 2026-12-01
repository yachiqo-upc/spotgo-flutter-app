import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotgo_mobile_app/app/spotgo_admin_app.dart';
import 'package:spotgo_mobile_app/app/app_scope.dart';
import 'package:spotgo_mobile_app/core/theme/app_theme.dart';
import 'package:spotgo_mobile_app/data/mock/mock_auth_repository.dart';
import 'package:spotgo_mobile_app/data/mock/mock_parking_repository.dart';
import 'package:spotgo_mobile_app/data/models/admin_account.dart';
import 'package:spotgo_mobile_app/data/models/parking_snapshot.dart';
import 'package:spotgo_mobile_app/data/models/parking_spot.dart';
import 'package:spotgo_mobile_app/data/models/parking_zone.dart';
import 'package:spotgo_mobile_app/data/remote/remote_parking_repository.dart';
import 'package:spotgo_mobile_app/data/remote/spotgo_api.dart';
import 'package:spotgo_mobile_app/features/zones/zone_infrastructure_screen.dart';
import 'package:spotgo_mobile_app/features/occupancy/occupancy_screen.dart';
import 'package:spotgo_mobile_app/state/admin_controller.dart';

class _FloorPlanRepository extends RemoteParkingRepository {
  _FloorPlanRepository() : super(SpotGoApi(Uri.parse('http://localhost')));

  Map<String, Set<SpotType>>? saved;

  @override
  Future<FloorPlanPreview?> currentFloorPlan(
    String zoneId, {
    bool includeImage = true,
  }) async => const FloorPlanPreview(
    version: 1,
    image: null,
    spots: [FloorPlanSpot('A-01', .1, .1, .2, .2)],
  );

  @override
  Future<void> updatePublishedSpotTypes(
    String zoneId,
    int version,
    Map<String, Set<SpotType>> types,
  ) async {
    saved = types;
  }

  @override
  Future<ParkingSnapshot> fetchSnapshot() =>
      MockParkingRepository(latency: Duration.zero).fetchSnapshot();
}

class _SpotPolicyRepository extends _FloorPlanRepository {
  late ParkingSnapshot useSnapshot;

  @override
  Future<ParkingSnapshot> fetchSnapshot() async => useSnapshot;
}

class _BillingApi extends SpotGoApi {
  _BillingApi() : super(Uri.parse('https://example.test')) {
    tenant = {
      'name': 'Parking Demo',
      'address': 'Av. Demo 123',
      'ruc': '20000000001',
      'contactData': {'email': 'billing@example.test'},
    };
  }

  int quoteRequests = 0;

  @override
  Future<Json> object(
    String path, {
    String method = 'GET',
    Json? body,
    bool auth = true,
    Duration? cacheFor,
  }) async {
    if (path == '/business-billing') return {'ruc': '20000000001'};
    if (path == '/subscriptions/plans/TENANT_MONTHLY/quote') {
      quoteRequests++;
      return {
        'parking_spot_count': 76,
        'app_usage_price': 30,
        'price_per_iot_device': 1,
        'price': 106,
      };
    }
    throw StateError('Unexpected billing path');
  }

  @override
  Future<List<Json>> list(String path, [Map<String, String>? query]) async =>
      const [];
}

Widget _app() => SpotGoAdminApp(
  authRepository: MockAuthRepository(latency: Duration.zero),
  parkingRepository: MockParkingRepository(latency: Duration.zero),
  liveRefreshInterval: null,
);

Future<void> _signIn(WidgetTester tester) async {
  await tester.enterText(
    find.byKey(const Key('login-email')),
    'admin@spotgo.pe',
  );
  await tester.enterText(
    find.byKey(const Key('login-password')),
    'SpotGo2026!',
  );
  final submit = find.byKey(const Key('login-submit'));
  await tester.ensureVisible(submit);
  await tester.tap(submit);
  await tester.pumpAndSettle();
}

Future<void> _selectTab(WidgetTester tester, String label) async {
  final tab = find.descendant(
    of: find.byType(NavigationBar),
    matching: find.text(label),
  );
  await tester.ensureVisible(tab);
  await tester.tap(tab);
  await tester.pumpAndSettle();
}

class _InterruptibleParkingRepository extends MockParkingRepository {
  _InterruptibleParkingRepository() : super(latency: Duration.zero);

  bool online = true;

  @override
  Future<ParkingSnapshot> fetchSnapshot() async {
    if (!online) throw StateError('Offline');
    return super.fetchSnapshot();
  }
}

void main() {
  testWidgets('billing uses facility details and retains its loaded view', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final api = _BillingApi();
    addTearDown(api.dispose);
    await tester.pumpWidget(
      SpotGoAdminApp(
        authRepository: MockAuthRepository(latency: Duration.zero),
        parkingRepository: MockParkingRepository(latency: Duration.zero),
        billingApi: api,
        liveRefreshInterval: null,
      ),
    );
    await _signIn(tester);
    await _selectTab(tester, 'Billing');

    expect(find.textContaining('106.00 / month'), findsOneWidget);
    expect(find.textContaining('30.00 + S/ 1.00'), findsOneWidget);
    expect(find.text('Parking Demo'), findsOneWidget);
    expect(find.textContaining('billing@example.test'), findsOneWidget);
    expect(find.text('Av. Demo 123'), findsOneWidget);
    await _selectTab(tester, 'Dashboard');
    await _selectTab(tester, 'Billing');
    expect(api.quoteRequests, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('spot actions respect zone staff permission and occupancy', (
    tester,
  ) async {
    final base = (await tester.runAsync(
      () => MockParkingRepository(latency: Duration.zero).fetchSnapshot(),
    ))!;
    final spot = base.spots.firstWhere((spot) => spot.id == 'A-01');
    final zone = base.zones.firstWhere((zone) => zone.id == spot.zoneId);
    final repository = _SpotPolicyRepository();
    addTearDown(repository.api.dispose);

    Future<void> verify(
      Set<AccessProfile> profiles,
      ParkingSpot selected, {
      required bool guest,
      required bool employee,
    }) async {
      repository.useSnapshot = ParkingSnapshot(
        facilityName: base.facilityName,
        district: base.district,
        zones: [zone.copyWith(authorizedProfiles: profiles)],
        spots: [selected],
        alerts: const [],
        guestSessions: const [],
        outstandingBalances: 0,
        audit: const [],
        updatedAt: base.updatedAt,
      );
      final admin = AdminController(
        repository: repository,
        account: const AdminAccount(
          id: 'admin',
          fullName: 'Admin',
          email: 'admin@example.test',
          role: UserRole.parkingAdmin,
          enabled: true,
          facilityName: 'Parking',
          district: 'Lima',
        ),
      );
      await admin.load();
      await tester.pumpWidget(
        MaterialApp(
          home: AdminScope(
            controller: admin,
            child: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showSpotDetails(context, selected),
                  child: const Text('Open spot'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open spot'));
      await tester.pumpAndSettle();
      expect(
        find.text('Start guest session here'),
        guest ? findsOneWidget : findsNothing,
      );
      expect(
        find.text('Assign spot to employee'),
        employee ? findsOneWidget : findsNothing,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      admin.dispose();
    }

    await verify({AccessProfile.standard}, spot, guest: true, employee: false);
    await verify(
      {AccessProfile.tenantStaff},
      spot,
      guest: true,
      employee: true,
    );
    await verify(
      {AccessProfile.tenantStaff},
      spot.copyWith(guestSessionId: 'guest'),
      guest: false,
      employee: false,
    );
  });

  testWidgets('retains operational data and retries on another tab', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final repository = _InterruptibleParkingRepository();
    await tester.pumpWidget(
      SpotGoAdminApp(
        authRepository: MockAuthRepository(latency: Duration.zero),
        parkingRepository: repository,
        liveRefreshInterval: const Duration(seconds: 5),
      ),
    );
    await _signIn(tester);
    await _selectTab(tester, 'Billing');
    repository.online = false;
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.textContaining('Last updated'), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);

    repository.online = true;
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.textContaining('Last updated'), findsNothing);
    await _selectTab(tester, 'Dashboard');
    expect(find.byKey(const Key('metric-occupancy')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('published floor plan opens the editor and saves spot labels', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final repository = _FloorPlanRepository();
    final controller = AdminController(
      repository: repository,
      account: const AdminAccount(
        id: 'admin',
        fullName: 'Admin',
        email: 'admin@example.test',
        role: UserRole.parkingAdmin,
        enabled: true,
        facilityName: 'Parking',
        district: 'Lima',
      ),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: AdminScope(
          controller: controller,
          child: const ZoneInfrastructureScreen(zoneId: 'floor'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit spots'));
    await tester.pumpAndSettle();
    final sheet = find.byKey(const Key('spot-label-editor'));
    expect(sheet, findsOneWidget);
    expect(find.byType(BottomSheet), findsOneWidget);
    await tester.tap(find.descendant(of: sheet, matching: find.text('A-01')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Electric charging (EV)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(repository.saved, {
      'A-01': {SpotType.ev},
    });
  });
  testWidgets('Translate changes only the sign-in language', (tester) async {
    await tester.pumpWidget(_app());
    await tester.tap(find.byTooltip('Change language'));
    await tester.pumpAndSettle();
    expect(find.text('Language'), findsOneWidget);
    expect(find.text('Sign in to get started.'), findsNothing);
    expect(find.byKey(const Key('sign-out')), findsNothing);
    await tester.tap(find.text('Español'));
    await tester.pumpAndSettle();
    expect(find.text('Iniciar sesión', findRichText: true), findsWidgets);
    expect(find.byKey(const Key('terms-profile-link')), findsNothing);
  });
  testWidgets('Account switches the dashboard and navigation to Spanish', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    await _signIn(tester);
    await tester.tap(find.byTooltip('Account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Español'));
    await tester.pumpAndSettle();
    expect(find.text('Idioma', findRichText: true), findsOneWidget);
    expect(find.text('Cerrar sesión', findRichText: true), findsOneWidget);
    expect(
      find.text('Panel del administrador', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('Ocupación', findRichText: true), findsWidgets);
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(find.text('Language'), findsOneWidget);
  });
  testWidgets('login reaches the dashboard and its live metrics', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    await _signIn(tester);

    expect(find.text('Administrator dashboard'), findsOneWidget);
    expect(find.byKey(const Key('metric-occupancy')), findsOneWidget);
    expect(find.byKey(const Key('metric-available')), findsOneWidget);
    expect(find.byKey(const Key('metric-alerts')), findsOneWidget);
    expect(find.byKey(const Key('metric-guests')), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Status filter shows an alert after it is resolved', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    await _signIn(tester);
    await _selectTab(tester, 'Alerts');

    expect(find.byKey(const Key('alert-card-AL-2001')), findsOneWidget);
    expect(find.byKey(const Key('alert-card-AL-2005')), findsOneWidget);

    final card = find.byKey(const Key('alert-card-AL-2001'));
    await tester.ensureVisible(card);
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(find.text('Alert detail'), findsOneWidget);

    final resolvedChoice = find.text('Resolved');
    await tester.ensureVisible(resolvedChoice);
    await tester.tap(resolvedChoice);
    await tester.pumpAndSettle();

    final action = find.byKey(const Key('alert-action'));
    await tester.ensureVisible(action);
    await tester.enterText(action, 'Replaced the sensor');
    final submit = find.byKey(const Key('alert-submit'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('Alert marked as resolved'), findsOneWidget);
    await tester.tap(find.text('Back to alerts'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('alert-card-AL-2001')), findsNothing);
    final resolvedFilter = find.byKey(const Key('alert-filter-resolved'));
    await tester.ensureVisible(resolvedFilter);
    await tester.tap(resolvedFilter);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('alert-card-AL-2001')), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('More creates a guest session and closes it after payment', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    await _signIn(tester);
    await _selectTab(tester, 'More');

    final guests = find.byKey(const Key('more-guests'));
    await tester.ensureVisible(guests);
    await tester.tap(guests);
    await tester.pumpAndSettle();
    expect(find.text('Guest parking sessions'), findsOneWidget);

    final newGuest = find.byKey(const Key('guest-new'));
    await tester.ensureVisible(newGuest);
    await tester.tap(newGuest);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('guest-plate')), 'Z9Q-731');

    final spot = find.byKey(const Key('guest-spot'));
    expect(find.text('Choose a floor first'), findsOneWidget);
    final floor = find.byWidgetPredicate((widget) {
      final key = widget.key;
      return key is ValueKey && key.value == ('guest-floor', null);
    });
    await tester.ensureVisible(floor);
    await tester.tap(floor);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Zone A · Level 1').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(spot);
    await tester.tap(spot);
    await tester.pumpAndSettle();
    final availableSpot = find.text('A-01').last;
    await tester.ensureVisible(availableSpot);
    await tester.tap(availableSpot);
    await tester.pumpAndSettle();

    final start = find.byKey(const Key('guest-start'));
    await tester.ensureVisible(start);
    await tester.tap(start);
    await tester.pumpAndSettle();
    final plate = find.text('Z9Q-731');
    expect(plate, findsOneWidget);
    await tester.ensureVisible(plate);
    await tester.tap(plate);
    await tester.pumpAndSettle();

    final exit = find.byKey(const Key('guest-register-exit'));
    ScaffoldMessenger.of(tester.element(exit)).removeCurrentSnackBar();
    await tester.pumpAndSettle();
    await tester.ensureVisible(exit);
    await tester.tap(exit);
    await tester.pumpAndSettle();
    expect(find.text('Amount due'), findsOneWidget);

    final collected = find.byKey(const Key('guest-collected'));
    await tester.ensureVisible(collected);
    await tester.tap(collected);
    await tester.pumpAndSettle();
    final confirm = find.byKey(const Key('guest-confirm-payment'));
    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.text('Payment confirmed'), findsOneWidget);
    expect(find.text('Session closed'), findsOneWidget);
    expect(find.byKey(const Key('guest-confirm-payment')), findsNothing);

    await tester.pumpWidget(const SizedBox());
  });
}
