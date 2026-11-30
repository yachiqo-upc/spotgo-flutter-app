import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../core/theme/app_theme.dart';
import '../data/mock/mock_auth_repository.dart';
import '../data/mock/mock_monitoring_repository.dart';
import '../data/mock/mock_parking_repository.dart';
import '../data/remote/remote_auth_repository.dart';
import '../data/remote/remote_billing_repository.dart';
import '../data/remote/spotgo_api.dart';
import '../data/repositories/auth_repository.dart';
import '../data/repositories/billing_repository.dart';
import '../data/repositories/monitoring_repository.dart';
import '../data/repositories/parking_repository.dart';
import '../features/auth/login_screen.dart';
import '../features/shell/admin_shell.dart';
import '../l10n/app_localizations.dart';
import '../state/auth_controller.dart';
import '../state/billing_controller.dart';
import '../state/monitoring_controller.dart';
import '../state/reports_controller.dart';
import 'app_scope.dart';

class SpotGoAdminApp extends StatefulWidget {
  const SpotGoAdminApp({
    super.key,
    this.authRepository,
    this.parkingRepository,
    this.billingRepository,
    this.monitoringRepository,
    this.billingApi,
    this.liveRefreshInterval = const Duration(seconds: 5),
  });

  final AuthRepository? authRepository;
  final ParkingRepository? parkingRepository;
  final BillingRepository? billingRepository;
  final MonitoringRepository? monitoringRepository;
  final SpotGoApi? billingApi;

  /// Polling period for live occupancy (US05 requires updates within 5 s).
  /// Null disables polling (used by tests).
  final Duration? liveRefreshInterval;

  @override
  State<SpotGoAdminApp> createState() => _SpotGoAdminAppState();
}

class _SpotGoAdminAppState extends State<SpotGoAdminApp> {
  static const _preferences = MethodChannel('spotgo/admin-preferences');
  String _language = 'en-US';
  bool _languageChosen = false;
  late final AuthController _auth = AuthController(
    widget.authRepository ?? MockAuthRepository(),
  );
  late final ParkingRepository _parkingRepository =
      widget.parkingRepository ?? MockParkingRepository();
  late final BillingController _billing = BillingController(
    repository: _resolveBillingRepository(),
  );
  late final MonitoringRepository _monitoringRepository =
      widget.monitoringRepository ?? MockMonitoringRepository();
  late final MonitoringController _monitoring = MonitoringController(
    repository: _monitoringRepository,
    debugReadingWritesEnabled: const bool.fromEnvironment(
      'SPOTGO_DEBUG_SENSOR_READINGS',
    ),
  );
  late final ReportsController _reports = ReportsController(
    repository: _monitoringRepository,
  );

  BillingRepository _resolveBillingRepository() {
    final repository = widget.billingRepository;
    if (repository != null) return repository;
    final api = widget.billingApi;
    if (api == null) {
      throw StateError(
        'Provide a BillingRepository or a SpotGoApi for remote billing.',
      );
    }
    return RemoteBillingRepository(api);
  }

  @override
  void initState() {
    super.initState();
    final repository = widget.authRepository;
    if (repository is RemoteAuthRepository) {
      repository.api.onSessionExpired = _auth.handleSessionExpired;
    }
    _auth.initialize();
    _loadLanguage();
  }

  Future<void> _loadLanguage() async {
    try {
      final saved = await _preferences.invokeMethod<String>('getLanguage');
      if (mounted && !_languageChosen && saved == 'es-419') {
        setState(() => _language = saved!);
      }
    } on MissingPluginException {
      // The host does not provide persistent app preferences.
    } on PlatformException {
      // Use the default locale when preferences cannot be read.
    }
  }

  void _changeLanguage(String language) {
    if (language == _language) return;
    final previous = _language;
    _languageChosen = true;
    setState(() => _language = language);
    _recordLanguage(previous, language);
  }

  Future<void> _recordLanguage(String previous, String language) async {
    try {
      await _preferences.invokeMethod<void>('setLanguage', language);
    } on MissingPluginException {
      // The in-memory choice still applies on this host.
    } on PlatformException {
      // The in-memory choice still applies if persistence fails.
    }
    final api = widget.billingApi;
    if (api == null) return;
    try {
      await api.request(
        '/audit-entries/language',
        method: 'POST',
        body: {'before': previous, 'after': language},
      );
    } catch (_) {
      // Local language selection remains available offline.
    }
  }

  @override
  void dispose() {
    _auth.dispose();
    _billing.dispose();
    _monitoring.dispose();
    _reports.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      auth: _auth,
      parkingRepository: _parkingRepository,
      billing: _billing,
      monitoring: _monitoring,
      reports: _reports,
      billingApi: widget.billingApi,
      language: _language,
      changeLanguage: _changeLanguage,
      child: MaterialApp(
        title: 'SpotGo Parking Admin',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark(),
        locale: _language == 'es-419'
            ? const Locale('es', '419')
            : const Locale('en', 'US'),
        supportedLocales: const [Locale('en', 'US'), Locale('es', '419')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: ListenableBuilder(
          listenable: _auth,
          builder: (context, _) {
            final account = _auth.account;
            if (account == null) {
              return LoginScreen(showDemoHint: widget.authRepository == null);
            }
            return AdminShell(
              key: ValueKey(account.id),
              account: account,
              repository: _parkingRepository,
              liveRefreshInterval: widget.liveRefreshInterval,
            );
          },
        ),
      ),
    );
  }
}
