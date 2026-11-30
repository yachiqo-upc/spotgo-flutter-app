import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../core/theme/app_theme.dart';
import '../data/mock/mock_auth_repository.dart';
import '../data/mock/mock_parking_repository.dart';
import '../data/remote/spotgo_api.dart';
import '../data/repositories/auth_repository.dart';
import '../data/repositories/parking_repository.dart';
import '../features/auth/login_screen.dart';
import '../features/shell/admin_shell.dart';
import '../l10n/app_localizations.dart';
import '../state/auth_controller.dart';
import 'app_scope.dart';

class SpotGoAdminApp extends StatefulWidget {
  const SpotGoAdminApp({
    super.key,
    this.authRepository,
    this.parkingRepository,
    this.billingApi,
    this.googleClientId = '',
    this.liveRefreshInterval = const Duration(seconds: 5),
  });

  final AuthRepository? authRepository;
  final ParkingRepository? parkingRepository;
  final SpotGoApi? billingApi;

  /// OAuth client ID used by Google sign-in. Empty keeps the Google entry
  /// point hidden (tests and builds without `--dart-define=GOOGLE_CLIENT_ID`).
  final String googleClientId;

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

  @override
  void initState() {
    super.initState();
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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      auth: _auth,
      parkingRepository: _parkingRepository,
      billingApi: widget.billingApi,
      googleClientId: widget.googleClientId,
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
