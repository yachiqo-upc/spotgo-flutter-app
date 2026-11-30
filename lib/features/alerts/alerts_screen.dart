import 'package:spotgo_mobile_app/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

import '../../app/admin_navigation.dart';
import '../../app/app_scope.dart';
import '../../core/widgets/choice_chip_bar.dart';
import '../../core/widgets/cards.dart';
import '../../core/widgets/page_layout.dart';
import '../../core/widgets/state_views.dart';
import '../../data/models/operational_alert.dart';
import '../../state/admin_controller.dart';
import '../shell/account_sheet.dart';
import 'alert_detail_screen.dart';
import 'alert_widgets.dart';

enum _AlertFilter {
  all('All'),
  unresolved('Unresolved'),
  maintenance('In maintenance'),
  resolved('Resolved');

  const _AlertFilter(this.label);
  final String label;
}

class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key});

  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  _AlertFilter _status = _AlertFilter.unresolved;

  List<OperationalAlert> _visibleAlerts(AdminController admin) {
    return admin.alerts.where((alert) {
      final maintenance =
          alert.isPending && alert.type == AlertType.spotMaintenance;
      final statusMatches = switch (_status) {
        _AlertFilter.unresolved => alert.isPending && !maintenance,
        _AlertFilter.maintenance => maintenance,
        _AlertFilter.resolved => !alert.isPending,
        _ => true,
      };
      return statusMatches;
    }).toList();
  }

  Widget _filters(
    String title,
    List<_AlertFilter> options,
    _AlertFilter value,
    ValueChanged<_AlertFilter> onChanged,
  ) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TrText(title, style: Theme.of(context).textTheme.labelMedium),
        const SizedBox(height: 4),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final option in options)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChipBar<_AlertFilter>(
                    key: Key(
                      'alert-filter-${option == _AlertFilter.all ? title : option.name}',
                    ),
                    options: [ChipOption(option, option.label)],
                    selected: value,
                    onSelected: onChanged,
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final admin = AdminScope.of(context);
    if (!admin.hasData) {
      if (admin.error != null) {
        return ErrorView(message: admin.error!, onRetry: admin.load);
      }
      return const LoadingView(message: 'Loading alerts...');
    }

    final alerts = _visibleAlerts(admin);
    return RefreshIndicator(
      onRefresh: admin.refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          PageContainer(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ScreenHeader(
                  title: 'Operational alerts',
                  subtitle: 'Spot, sensor and occupancy issues',
                  onProfileTap: () => showAccountSheet(context),
                ),
                _filters(
                  'Status',
                  const [
                    _AlertFilter.all,
                    _AlertFilter.unresolved,
                    _AlertFilter.maintenance,
                    _AlertFilter.resolved,
                  ],
                  _status,
                  (value) => setState(() => _status = value),
                ),
                if (admin.error != null) ...[
                  const SizedBox(height: 12),
                  NoticeCard(message: admin.error!, icon: Icons.info_outline),
                ],
                const SizedBox(height: 16),
                if (alerts.isEmpty)
                  const EmptyView(
                    title: 'No alerts in this filter',
                    message: 'Pull down to check for new operational alerts.',
                    icon: Icons.notifications_none,
                  )
                else
                  for (final alert in alerts) ...[
                    AlertCard(
                      key: Key('alert-card-${alert.id}'),
                      alert: alert,
                      now: admin.now,
                      onTap: () {
                        pushAdminPage<void>(
                          context,
                          AlertDetailScreen(alertId: alert.id),
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                  ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
