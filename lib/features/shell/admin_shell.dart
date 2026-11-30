import 'package:spotgo_mobile_app/l10n/app_localizations.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_scope.dart';
import '../../core/widgets/state_views.dart';
import '../../data/models/admin_account.dart';
import '../../data/repositories/parking_repository.dart';
import '../../state/admin_controller.dart';
import '../alerts/alerts_screen.dart';
import '../billing/billing_screen.dart';
import '../guests/guest_sessions_screen.dart';
import '../zones/parking_zones_screen.dart';
import '../dashboard/dashboard_screen.dart';
import '../occupancy/occupancy_screen.dart';
import 'more_screen.dart';
import 'audit_history_screen.dart';
import 'employees_screen.dart';
import '../zones/parking_configuration_screen.dart';

enum AdminTab { dashboard, occupancy, alerts, billing, more }

/// Root of the authenticated area: bottom navigation from the mockups and
/// lifecycle of the [AdminController].
class AdminShell extends StatefulWidget {
  const AdminShell({
    super.key,
    required this.account,
    required this.repository,
    this.liveRefreshInterval,
  });

  final AdminAccount account;
  final ParkingRepository repository;
  final Duration? liveRefreshInterval;

  static AdminShellState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<AdminShellState>();

  @override
  State<AdminShell> createState() => AdminShellState();
}

class AdminShellState extends State<AdminShell> with WidgetsBindingObserver {
  late final AdminController _controller;
  Timer? _liveTimer;
  Duration? _liveRefreshInterval;
  AdminTab _tab = AdminTab.dashboard;
  AdminTab _returnTab = AdminTab.dashboard;

  final _moreNavigatorKey = GlobalKey<NavigatorState>();

  AdminTab get tab => _tab;

  void selectTab(AdminTab tab) {
    if (tab == AdminTab.more) {
      unawaited(_showMore());
      return;
    }
    setState(() => _tab = tab);
    if (tab == AdminTab.occupancy) {
      _loadOccupancy();
      _startOccupancyPolling();
    } else {
      _stopOccupancyPolling();
    }
  }

  void _startOccupancyPolling() {
    _stopOccupancyPolling();
    final interval = _liveRefreshInterval;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (interval == null ||
        lifecycle != null && lifecycle != AppLifecycleState.resumed) {
      return;
    }
    _liveTimer = Timer.periodic(interval, (_) {
      final monitoring = AppScope.of(context).monitoring;
      if (_tab == AdminTab.occupancy &&
          _controller.hasData &&
          !_controller.loading &&
          !monitoring.loading &&
          !monitoring.forbidden) {
        _controller.refresh();
        monitoring.refresh();
      }
    });
  }

  void _stopOccupancyPolling() {
    _liveTimer?.cancel();
    _liveTimer = null;
  }

  void _loadOccupancy() {
    final monitoring = AppScope.of(context).monitoring;
    if (_controller.hasData) _controller.refresh();
    if (monitoring.forbidden || monitoring.loading) return;
    if (monitoring.loaded) {
      monitoring.refresh();
    } else {
      monitoring.load();
    }
  }

  /// Sections of the More tab keep the bottom navigation, as in the mockups.
  static Route<void> moreSectionRoute(Widget page) =>
      MaterialPageRoute<void>(builder: (_) => Scaffold(body: page));

  void openMoreSection(Widget page) {
    if (_tab != AdminTab.more) _returnTab = _tab;
    setState(() => _tab = AdminTab.more);
    _stopOccupancyPolling();
    final navigator = _moreNavigatorKey.currentState;
    if (navigator == null) return;
    navigator.popUntil((route) => route.isFirst);
    unawaited(
      navigator.push(moreSectionRoute(page)).then((_) {
        if (mounted && _tab == AdminTab.more && !navigator.canPop()) {
          setState(() => _tab = _returnTab);
        }
      }),
    );
  }

  Future<void> _showMore() async {
    if (!_controller.hasData) return;
    final destination = await showModalBottomSheet<MoreDestination>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => MoreScreen(
        facilityName: _controller.facilityName,
        hasInfrastructure: _controller.liveParking != null,
      ),
    );
    if (!mounted) return;
    switch (destination) {
      case MoreDestination.zones:
        openMoreSection(const ParkingZonesScreen());
      case MoreDestination.guests:
        openMoreSection(const GuestSessionsScreen());
      case MoreDestination.infrastructure:
        openMoreSection(
          ParkingZonesScreen(
            infrastructureOnly: true,
            onPlanSaved: () => openMoreSection(const ParkingZonesScreen()),
          ),
        );
      case MoreDestination.audit:
        openMoreSection(const AuditHistoryScreen());
      case MoreDestination.configuration:
        openMoreSection(const ParkingConfigurationScreen());
      case MoreDestination.employees:
        openMoreSection(const EmployeesScreen());
      case null:
        break;
    }
  }

  void _handleBack(bool didPop, Object? result) {
    if (didPop) return;
    final navigator = _moreNavigatorKey.currentState;
    if (_tab == AdminTab.more && navigator != null && navigator.canPop()) {
      navigator.pop();
    } else if (_tab != AdminTab.dashboard) {
      setState(() => _tab = AdminTab.dashboard);
      _stopOccupancyPolling();
    } else {
      SystemNavigator.pop();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _tab == AdminTab.occupancy) {
      _loadOccupancy();
      _startOccupancyPolling();
    } else if (state != AppLifecycleState.resumed) {
      _stopOccupancyPolling();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = AdminController(
      repository: widget.repository,
      account: widget.account,
    );
    _controller.load();
    final interval = widget.liveRefreshInterval;
    if (interval != null) {
      _liveTimer = Timer.periodic(interval, (_) {
        if (_tab != AdminTab.more &&
            _tab != AdminTab.billing &&
            _controller.hasData &&
            !_controller.loading) {
          _controller.refresh();
        }
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopOccupancyPolling();
    _controller.dispose();
    super.dispose();
  }

  Widget _tabBody(AdminTab tab) => switch (tab) {
    AdminTab.dashboard => const DashboardScreen(),
    AdminTab.occupancy => const OccupancyScreen(),
    AdminTab.alerts => const AlertsScreen(),
    AdminTab.billing =>
      _tab != AdminTab.billing
          ? const SizedBox.shrink()
          : switch (AppScope.of(context).billingApi) {
              final api? => BillingScreen(api: api),
              null => const Center(
                child: TrText('Connect to SpotGo to view billing.'),
              ),
            },
    AdminTab.more => Navigator(
      key: _moreNavigatorKey,
      onGenerateRoute: (_) =>
          MaterialPageRoute<void>(builder: (_) => const SizedBox.shrink()),
    ),
  };

  @override
  Widget build(BuildContext context) {
    return AdminScope(
      controller: _controller,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: _handleBack,
        child: Scaffold(
          body: SafeArea(
            bottom: false,
            child: ListenableBuilder(
              listenable: _controller,
              builder: (context, _) {
                if (!_controller.hasData) {
                  if (_controller.error != null) {
                    return ErrorView(
                      message: _controller.error!,
                      onRetry: _controller.load,
                    );
                  }
                  return const LoadingView(message: 'Loading parking data...');
                }
                return IndexedStack(
                  index: _tab.index,
                  children: [for (final tab in AdminTab.values) _tabBody(tab)],
                );
              },
            ),
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _tab.index,
            onDestinationSelected: (index) => selectTab(AdminTab.values[index]),
            destinations: [
              NavigationDestination(
                icon: const Icon(Icons.directions_car_outlined),
                selectedIcon: const Icon(Icons.directions_car),
                label: context.tr('Dashboard'),
              ),
              NavigationDestination(
                icon: const Icon(Icons.location_on_outlined),
                selectedIcon: const Icon(Icons.location_on),
                label: context.tr('Occupancy'),
              ),
              NavigationDestination(
                icon: const Icon(Icons.notifications_none),
                selectedIcon: const Icon(Icons.notifications),
                label: context.tr('Alerts'),
              ),
              NavigationDestination(
                icon: const Icon(Icons.receipt_long_outlined),
                selectedIcon: const Icon(Icons.receipt_long),
                label: context.tr('Billing'),
              ),
              NavigationDestination(
                icon: const Icon(Icons.more_horiz),
                label: context.tr('More'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
