import 'package:spotgo_mobile_app/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/widgets/cards.dart';
import '../../core/widgets/state_views.dart';
import '../../data/models/parking_snapshot.dart';

class AuditHistoryScreen extends StatefulWidget {
  const AuditHistoryScreen({super.key});

  @override
  State<AuditHistoryScreen> createState() => _AuditHistoryScreenState();
}

class _AuditHistoryScreenState extends State<AuditHistoryScreen> {
  final _entries = <AuditEntry>[];
  int _page = 0;
  bool _loading = false;
  bool _hasMore = false;
  bool _started = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final repository = AdminScope.of(context).liveParking;
    if (repository != null) _load(reload: true);
  }

  Future<void> _load({required bool reload}) async {
    final repository = AdminScope.of(context).liveParking;
    if (repository == null || _loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final page = reload ? 0 : _page;
    try {
      final result = await repository.auditHistory(page);
      if (!mounted) return;
      setState(() {
        if (reload) _entries.clear();
        _entries.addAll(result.entries);
        _hasMore = result.hasMore;
        _page = page + 1;
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not load audit history.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _dateTime(DateTime value) {
    final local = value.toLocal();
    final date =
        '${local.day.toString().padLeft(2, '0')}/'
        '${local.month.toString().padLeft(2, '0')}/${local.year}';
    final time = [
      local.hour,
      local.minute,
      local.second,
    ].map((part) => part.toString().padLeft(2, '0')).join(':');
    return '$date · $time';
  }

  String _detailValue(BuildContext context, String key, String value) {
    if (key == 'start_at' || key == 'end_at') {
      final time = DateTime.tryParse(value);
      return time == null ? value : _dateTime(time);
    }
    if (key == 'start_minute' || key == 'end_minute') {
      final minute = int.tryParse(value);
      if (minute != null && minute >= 0 && minute <= 1440) {
        return '${(minute ~/ 60).toString().padLeft(2, '0')}:'
            '${(minute % 60).toString().padLeft(2, '0')}';
      }
    }
    if (key == 'days') {
      const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      final days = RegExp(r'[1-7]')
          .allMatches(value)
          .map((day) => context.tr(names[int.parse(day[0]!) - 1]))
          .join(', ');
      return days.isEmpty ? value : days;
    }
    return switch (value) {
      'en-US' => context.tr('English'),
      'es-419' => context.tr('Spanish'),
      _ => context.tr(value),
    };
  }

  void _open(AuditEntry event) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TrText(event.action, style: Theme.of(sheet).textTheme.titleLarge),
              const SizedBox(height: 12),
              SectionCard(
                children: [
                  InfoRow(
                    title: 'Date and time',
                    subtitle: _dateTime(event.at),
                  ),
                  InfoRow(title: 'Recorded by', subtitle: event.actor),
                  if (event.accountId case final id?)
                    InfoRow(title: 'Account ID', subtitle: id),
                  if (event.source case final source?)
                    InfoRow(title: 'Source', subtitle: source),
                  if (event.result case final result?)
                    InfoRow(title: 'Result', subtitle: result),
                  if (event.before.isNotEmpty)
                    InfoRow(
                      title: 'Before',
                      subtitle: _detailValue(sheet, 'before', event.before),
                    ),
                  if (event.after.isNotEmpty)
                    InfoRow(
                      title: 'After',
                      subtitle: _detailValue(sheet, 'after', event.after),
                    ),
                  for (final detail in event.details.entries)
                    if (!const {
                      'actor_role',
                      'before',
                      'after',
                    }.contains(detail.key))
                      InfoRow(
                        title: detail.key.replaceAll('_', ' '),
                        subtitle: _detailValue(sheet, detail.key, detail.value),
                      ),
                ],
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => Navigator.pop(sheet),
                child: const TrText('Close'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final admin = AdminScope.of(context);
    final items = admin.usesLiveData ? _entries : admin.audit;
    return Scaffold(
      appBar: AppBar(title: const TrText('Audit history')),
      body: RefreshIndicator(
        onRefresh: () => _load(reload: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            if (_error case final message?) NoticeCard(message: message),
            if (_loading && items.isEmpty)
              const Center(child: CircularProgressIndicator())
            else if (items.isEmpty && _error == null)
              const EmptyView(
                icon: Icons.history,
                title: 'No actions recorded yet',
                message: 'Actions at this parking facility will appear here.',
              ),
            for (final event in items)
              Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: ListTile(
                  leading: const Icon(Icons.history_rounded),
                  title: TrText(event.action),
                  subtitle: Text(
                    '${context.tr(event.actor)} · ${_dateTime(event.at)}',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _open(event),
                ),
              ),
            if (_hasMore || _error != null)
              TextButton(
                onPressed: _loading ? null : () => _load(reload: _page == 0),
                child: TrText(
                  _loading
                      ? 'Loading…'
                      : _error == null
                      ? 'Load more'
                      : 'Retry',
                ),
              ),
          ],
        ),
      ),
    );
  }
}
