import 'package:flutter/widgets.dart';

import '../data/repositories/parking_repository.dart';
import '../data/remote/spotgo_api.dart';
import '../state/admin_controller.dart';
import '../state/auth_controller.dart';
import '../state/billing_controller.dart';
import '../state/monitoring_controller.dart';
import '../state/reports_controller.dart';

/// Exposes the app-wide dependencies without extra packages.
class AppScope extends InheritedWidget {
  const AppScope({
    super.key,
    required this.auth,
    required this.parkingRepository,
    required this.billing,
    required this.monitoring,
    required this.reports,
    this.billingApi,
    required this.language,
    required this.changeLanguage,
    required super.child,
  });

  final AuthController auth;
  final ParkingRepository parkingRepository;
  final BillingController billing;
  final MonitoringController monitoring;
  final ReportsController reports;
  final SpotGoApi? billingApi;
  final String language;
  final ValueChanged<String> changeLanguage;

  static AppScope of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope not found in the widget tree');
    return scope!;
  }

  @override
  bool updateShouldNotify(AppScope oldWidget) =>
      auth != oldWidget.auth ||
      parkingRepository != oldWidget.parkingRepository ||
      billing != oldWidget.billing ||
      monitoring != oldWidget.monitoring ||
      reports != oldWidget.reports ||
      billingApi != oldWidget.billingApi ||
      language != oldWidget.language;
}

/// Provides the signed in admin's [AdminController]; dependents rebuild
/// whenever it notifies.
class AdminScope extends InheritedNotifier<AdminController> {
  const AdminScope({
    super.key,
    required AdminController controller,
    required super.child,
  }) : super(notifier: controller);

  static AdminController of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AdminScope>();
    assert(scope != null, 'AdminScope not found in the widget tree');
    return scope!.notifier!;
  }
}
