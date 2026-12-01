import 'dart:typed_data';

import 'package:spotgo_mobile_app/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../app/app_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/cards.dart';
import '../../core/widgets/page_layout.dart';
import '../../core/widgets/state_views.dart';
import '../../data/models/parking_spot.dart';
import '../../data/repositories/parking_repository.dart';
import '../../domain/occupancy_report.dart';
import '../../state/admin_controller.dart';
import '../dashboard/dashboard_screen.dart';

/// Occupancy report of the facility grouped by period and zone (US08).
///
/// Shows the selected period's average and peak occupancy, an hourly bar
/// chart, the operational counters (overstays, completed guest sessions,
/// no-shows and incidents) and a per zone breakdown. Periods without records
/// say so instead of inferring values.
class OccupancyReportsScreen extends StatefulWidget {
  const OccupancyReportsScreen({super.key});

  @override
  State<OccupancyReportsScreen> createState() => _OccupancyReportsScreenState();
}

class _OccupancyReportsScreenState extends State<OccupancyReportsScreen> {
  late final ParkingRepository _repository;
  bool _started = false;
  bool _loading = true;
  String? _error;
  ReportRange _range = ReportRange.today;
  String _zoneId = '';
  int _requestId = 0;
  OccupancyReport? _report;
  bool _exporting = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _repository = AppScope.of(context).parkingRepository;
    _load(_range);
  }

  Future<void> _load(ReportRange range) async {
    final requestId = ++_requestId;
    final zoneId = _zoneId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final report = await _repository.fetchOccupancyReport(
        range,
        zoneId: zoneId.isEmpty ? null : zoneId,
      );
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _report = report;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _error = 'Could not load the occupancy report.';
        _loading = false;
      });
    }
  }

  void _select(ReportRange range) {
    if (range == _range && _report != null) return;
    setState(() {
      _range = range;
      _report = null;
    });
    _load(range);
  }

  void _selectZone(String? zoneId) {
    if (zoneId == null || zoneId == _zoneId) return;
    setState(() {
      _zoneId = zoneId;
      _report = null;
    });
    _load(_range);
  }

  String get _subtitle => switch (_range) {
    ReportRange.today => 'Operational trends for today',
    ReportRange.last7Days => 'Operational trends for the last 7 days',
    ReportRange.last30Days => 'Operational trends for the last 30 days',
  };

  Widget _statusView() {
    if (_loading) return const LoadingView();
    return ErrorView(
      message: _error ?? 'Could not load the occupancy report.',
      onRetry: () => _load(_range),
    );
  }

  /// The export needs a finished report that actually holds records.
  bool get _canExport => !_exporting && (_report?.hasData ?? false);

  Future<void> _exportPdf() async {
    final report = _report;
    if (report == null || !report.hasData || _exporting) return;
    final subject = context.tr('Occupancy metrics');
    setState(() => _exporting = true);
    try {
      final bytes = await _createPdf(report);
      await Printing.sharePdf(
        bytes: bytes,
        filename: 'occupancy-report-${report.range.name}.pdf',
        subject: subject,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: TrText('The PDF could not be created.')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  /// Builds the whole document while the widget is still mounted, so no
  /// `BuildContext` is touched after an `await`.
  Future<Uint8List> _createPdf(OccupancyReport report) async {
    final content = _pdfContent(report, AdminScope.of(context));
    final document = pw.Document();
    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (_) => content,
      ),
    );
    return document.save();
  }

  /// Exported sections of the report as plain PDF widgets.
  List<pw.Widget> _pdfContent(OccupancyReport report, AdminController admin) {
    final window = '${_stamp(report.start)} – ${_stamp(report.end)}';
    final selectedZone =
        admin.zoneById(_zoneId)?.name ?? context.tr('All zones');
    final zoneNames = {for (final zone in admin.zones) zone.id: zone.name};
    final spotsByZone = <String, List<ParkingSpot>>{};
    for (final spot in admin.spots) {
      (spotsByZone[spot.zoneId] ??= []).add(spot);
    }
    final zoneRows = [
      for (final zone in report.zones)
        (zoneNames[zone.zoneId] ?? zone.zoneId, zone),
    ]..sort((a, b) => a.$1.toLowerCase().compareTo(b.$1.toLowerCase()));

    final border = pw.TableBorder.all(color: PdfColors.grey400);
    const cellStyle = pw.TextStyle(fontSize: 10);
    const headerStyle = pw.TextStyle(
      fontSize: 10,
      fontWeight: pw.FontWeight.bold,
    );
    const headerDecoration = pw.BoxDecoration(color: PdfColors.grey200);

    return [
      pw.Text(
        context.tr('Occupancy metrics'),
        style: const pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
      ),
      pw.SizedBox(height: 6),
      pw.Text(
        '${context.tr('Facility')}: ${admin.facilityName}',
        style: cellStyle,
      ),
      pw.Text(
        '${context.tr('Period')}: ${context.tr(report.range.label)} · $window',
        style: const pw.TextStyle(fontSize: 10),
      ),
      pw.Text('${context.tr('Zone')}: $selectedZone', style: cellStyle),
      pw.Text(
        '${context.tr('Generated at')} ${_stamp(DateTime.now())}',
        style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
      ),
      pw.SizedBox(height: 14),
      pw.TableHelper.fromTextArray(
        headerCount: 0,
        border: border,
        cellStyle: cellStyle,
        oddRowDecoration: const pw.BoxDecoration(color: PdfColors.grey100),
        data: [
          [
            context.tr('Avg occupancy'),
            report.average == null ? '—' : Formatters.percent(report.average!),
          ],
          [
            context.tr('Peak occupancy'),
            report.peak == null || report.peakAt == null
                ? '—'
                : '${Formatters.percent(report.peak!)} · '
                      '${Formatters.time(report.peakAt!)}',
          ],
          [context.tr('Overstays'), '${report.overstays}'],
          [
            context.tr('Completed guest sessions'),
            '${report.completedGuestSessions}',
          ],
          [context.tr('No-shows'), '${report.noShows}'],
          [context.tr('Incidents'), '${report.incidents}'],
        ],
      ),
      pw.SizedBox(height: 16),
      pw.Text(
        context.tr('Occupancy by hour'),
        style: const pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
      ),
      pw.SizedBox(height: 6),
      if (report.byHour.isEmpty)
        pw.Text(
          context.tr('No occupancy samples in this period.'),
          style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
        )
      else
        pw.TableHelper.fromTextArray(
          border: border,
          cellStyle: cellStyle,
          headerStyle: headerStyle,
          headerDecoration: headerDecoration,
          headers: [
            context.tr('Hour'),
            context.tr('Average'),
            context.tr('Peak'),
          ],
          data: [
            for (final hour in report.byHour)
              [
                '${hour.hour.toString().padLeft(2, '0')}:00',
                Formatters.percent(hour.average),
                Formatters.percent(hour.peak),
              ],
          ],
        ),
      pw.SizedBox(height: 16),
      pw.Text(
        context.tr('Zone performance'),
        style: const pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
      ),
      pw.SizedBox(height: 6),
      if (zoneRows.isEmpty)
        pw.Text(
          context.tr('No zone samples in this period.'),
          style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
        )
      else
        pw.TableHelper.fromTextArray(
          border: border,
          cellStyle: cellStyle,
          headerStyle: headerStyle,
          headerDecoration: headerDecoration,
          headers: [
            context.tr('Zone'),
            context.tr('Avg occupancy'),
            context.tr('Sensors'),
          ],
          data: [
            for (final (name, zone) in zoneRows)
              [
                name,
                Formatters.percent(zone.average),
                switch (_sensorLine(zone.zoneId, spotsByZone)) {
                  final line? => context.tr(line),
                  null => '—',
                },
              ],
          ],
        ),
    ];
  }

  /// `30/11/2026 15:42` in local time.
  String _stamp(DateTime value) {
    final local = value.toLocal();
    String two(int part) => part.toString().padLeft(2, '0');
    return '${two(local.day)}/${two(local.month)}/${local.year} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final report = _report;
    return Scaffold(
      appBar: AppBar(
        title: const TrText('Occupancy metrics'),
        actions: [
          IconButton(
            key: const Key('report-export-pdf'),
            tooltip: context.tr('Export PDF'),
            onPressed: _canExport ? _exportPdf : null,
            icon: const Icon(Icons.picture_as_pdf_outlined),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _load(_range),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            TrText(
              _subtitle,
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 12),
            _RangeSelector(selected: _range, onSelected: _select),
            const SizedBox(height: 12),
            InputDecorator(
              decoration: const InputDecoration(label: TrText('Zone')),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: _zoneId,
                  isExpanded: true,
                  isDense: true,
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: TrText('All zones'),
                    ),
                    for (final zone in AdminScope.of(context).zones)
                      DropdownMenuItem(value: zone.id, child: Text(zone.name)),
                    if (_zoneId.isNotEmpty &&
                        AdminScope.of(context).zoneById(_zoneId) == null)
                      DropdownMenuItem(value: _zoneId, child: Text(_zoneId)),
                  ],
                  onChanged: _selectZone,
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (report == null)
              _statusView()
            else
              ..._reportView(report, AdminScope.of(context)),
          ],
        ),
      ),
    );
  }

  List<Widget> _reportView(OccupancyReport report, AdminController admin) {
    final zoneNames = {for (final zone in admin.zones) zone.id: zone.name};
    final spotsByZone = <String, List<ParkingSpot>>{};
    for (final spot in admin.spots) {
      (spotsByZone[spot.zoneId] ??= []).add(spot);
    }
    final zoneRows = [
      for (final zone in report.zones)
        (zoneNames[zone.zoneId] ?? zone.zoneId, zone),
    ]..sort((a, b) => a.$1.toLowerCase().compareTo(b.$1.toLowerCase()));

    return [
      if (_error case final message?) ...[
        NoticeCard(message: message),
        const SizedBox(height: 12),
      ],
      if (!report.hasData)
        const EmptyView(
          icon: Icons.bar_chart_rounded,
          title: 'No data for this period',
          message: 'No occupancy samples in this period.',
        )
      else ...[
        MetricGrid(
          children: [
            MetricCard(
              value: report.average == null
                  ? '—'
                  : Formatters.percent(report.average!),
              label: 'Avg occupancy',
              valueColor: AppColors.primary,
              progress: report.average,
            ),
            MetricCard(
              value: report.peak == null
                  ? '—'
                  : Formatters.percent(report.peak!),
              label: 'Peak occupancy',
              valueColor: AppColors.success,
              progress: report.peak,
            ),
            MetricCard(
              value: '${report.overstays}',
              label: 'Overstays',
              valueColor: AppColors.warning,
            ),
            MetricCard(
              value: '${report.completedGuestSessions}',
              label: 'Completed guest sessions',
              valueColor: AppColors.success,
            ),
            MetricCard(
              value: '${report.noShows}',
              label: 'No-shows',
              valueColor: AppColors.danger,
            ),
            MetricCard(
              value: '${report.incidents}',
              label: 'Incidents',
              valueColor: AppColors.warning,
            ),
          ],
        ),
        const SizedBox(height: 16),
        _hourCard(report),
        const SizedBox(height: 4),
        const SectionTitle('Zone performance'),
        if (zoneRows.isEmpty)
          const NoticeCard(message: 'No zone samples in this period.')
        else
          SectionCard(
            children: [
              for (final (name, zone) in zoneRows)
                InfoRow(
                  title: name,
                  subtitle: '${Formatters.percent(zone.average)} avg occupancy',
                  trailing: _sensorLine(zone.zoneId, spotsByZone) ?? '—',
                ),
            ],
          ),
      ],
    ];
  }

  Widget _hourCard(OccupancyReport report) {
    final peak = report.peak;
    final peakAt = report.peakAt;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TrText(
              'Occupancy by hour',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (peak != null && peakAt != null) ...[
              const SizedBox(height: 2),
              TrText(
                'Peak ${Formatters.percent(peak)} · ${Formatters.time(peakAt)}',
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                ),
              ),
            ],
            const SizedBox(height: 14),
            if (report.byHour.isEmpty)
              const TrText(
                'No occupancy samples in this period.',
                style: TextStyle(color: AppColors.textMuted, fontSize: 13),
              )
            else
              SizedBox(
                width: double.infinity,
                height: 176,
                child: CustomPaint(painter: _HourlyPainter(report.byHour)),
              ),
          ],
        ),
      ),
    );
  }

  /// `46 / 64 online` for the zone's sensors, or `null` when it has none.
  static String? _sensorLine(
    String zoneId,
    Map<String, List<ParkingSpot>> spotsByZone,
  ) {
    final sensors = [
      for (final spot in spotsByZone[zoneId] ?? const <ParkingSpot>[])
        if (spot.hasSensor) spot,
    ];
    if (sensors.isEmpty) return null;
    final online = sensors.where((spot) => spot.sensorReliable).length;
    return '$online / ${sensors.length} online';
  }
}

/// Pill selector for Today / 7 days / 30 days, as in the mockup.
class _RangeSelector extends StatelessWidget {
  const _RangeSelector({required this.selected, required this.onSelected});

  final ReportRange selected;
  final ValueChanged<ReportRange> onSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        children: [
          for (final range in ReportRange.values)
            Expanded(
              child: Material(
                color: range == selected
                    ? AppColors.primary
                    : Colors.transparent,
                child: InkWell(
                  key: Key('report-range-${range.name}'),
                  onTap: () => onSelected(range),
                  child: Center(
                    child: TrText(
                      range.label,
                      style: TextStyle(
                        color: range == selected
                            ? AppColors.onPrimary
                            : AppColors.textSecondary,
                        fontSize: 14,
                        fontWeight: range == selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Bar chart of the average occupancy per hour of the day, painted without
/// chart packages. The highest hour is highlighted in green.
class _HourlyPainter extends CustomPainter {
  const _HourlyPainter(this.values);

  final List<HourOccupancy> values;

  @override
  void paint(Canvas canvas, Size size) {
    const labelSpace = 18.0;
    final chartHeight = size.height - labelSpace;
    if (chartHeight <= 0 || size.width <= 0) return;
    final slot = size.width / 24;
    final barWidth = (slot * 0.62).clamp(2.0, 22.0).toDouble();
    final byHour = {for (final item in values) item.hour: item};
    var peakHour = -1;
    var peakValue = -1.0;
    for (final item in values) {
      if (item.average > peakValue) {
        peakValue = item.average;
        peakHour = item.hour;
      }
    }

    final bar = Paint()..color = AppColors.primary;
    final peakBar = Paint()..color = AppColors.success;
    for (var hour = 0; hour < 24; hour++) {
      final item = byHour[hour];
      if (item == null) continue;
      final barHeight = (item.average * chartHeight)
          .clamp(2.0, chartHeight)
          .toDouble();
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          hour * slot + (slot - barWidth) / 2,
          chartHeight - barHeight,
          barWidth,
          barHeight,
        ),
        const Radius.circular(3),
      );
      canvas.drawRRect(rect, hour == peakHour ? peakBar : bar);
    }

    final baseline = Paint()
      ..color = AppColors.border
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(0, chartHeight + 0.5),
      Offset(size.width, chartHeight + 0.5),
      baseline,
    );

    for (var hour = 0; hour < 24; hour += 2) {
      final label = TextPainter(
        text: TextSpan(
          text: hour.toString().padLeft(2, '0'),
          style: const TextStyle(color: AppColors.textMuted, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(
        canvas,
        Offset(hour * slot + (slot - label.width) / 2, chartHeight + 5),
      );
    }
  }

  @override
  bool shouldRepaint(_HourlyPainter oldDelegate) =>
      oldDelegate.values != values;
}
