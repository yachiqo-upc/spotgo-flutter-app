import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotgo_mobile_app/app/spotgo_admin_app.dart';
import 'package:spotgo_mobile_app/data/mock/mock_auth_repository.dart';
import 'package:spotgo_mobile_app/data/mock/mock_parking_repository.dart';

Widget buildApp() => SpotGoAdminApp(
  authRepository: MockAuthRepository(latency: Duration.zero),
  parkingRepository: MockParkingRepository(latency: Duration.zero),
  liveRefreshInterval: null,
);

Future<void> signIn(
  WidgetTester tester, {
  String password = 'SpotGo2026!',
}) async {
  await tester.enterText(
    find.byKey(const Key('login-email')),
    'admin@spotgo.pe',
  );
  await tester.enterText(find.byKey(const Key('login-password')), password);
  await tester.ensureVisible(find.byKey(const Key('login-submit')));
  await tester.tap(find.byKey(const Key('login-submit')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows the Parking Admin sign in without public sign up', (
    tester,
  ) async {
    await tester.pumpWidget(buildApp());

    expect(find.text('Sign in'), findsWidgets);
    expect(find.textContaining('Create account'), findsNothing);
    expect(find.byKey(const Key('terms-login-link')), findsOneWidget);
  });

  testWidgets('accepts an existing account setup code without requesting one', (
    tester,
  ) async {
    await tester.pumpWidget(buildApp());
    final setup = find.byKey(const Key('login-setup-code'));
    await tester.ensureVisible(setup);
    await tester.tap(setup);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).first, 'admin@spotgo.pe');
    await tester.enterText(find.byKey(const Key('reset-code')), '123456');
    await tester.enterText(
      find.byKey(const Key('reset-password')),
      'NewSpotGo2026!',
    );
    final confirm = find.byKey(const Key('reset-confirm'));
    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    await tester.pumpAndSettle();

    final loginEmail = tester.widget<TextFormField>(
      find.byKey(const Key('login-email')),
    );
    expect(loginEmail.controller?.text, 'admin@spotgo.pe');
    expect(find.byKey(const Key('reset-code')), findsNothing);
    await signIn(tester, password: 'NewSpotGo2026!');
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('rejects invalid credentials', (tester) async {
    await tester.pumpWidget(buildApp());
    await signIn(tester, password: 'wrong-password');

    expect(find.text('Invalid email or password.'), findsOneWidget);
  });

  testWidgets('valid admin reaches the navigation shell and can sign out', (
    tester,
  ) async {
    await tester.pumpWidget(buildApp());
    await signIn(tester);

    expect(find.byType(NavigationBar), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('More'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Audit history'), findsOneWidget);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Account'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('terms-profile-link')), findsOneWidget);
    final signOut = find.byKey(const Key('sign-out'));
    await tester.ensureVisible(signOut);
    await tester.tap(signOut);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('login-submit')), findsOneWidget);
  });
}
