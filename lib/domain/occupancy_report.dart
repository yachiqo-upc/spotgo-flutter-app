/// Periods offered by the occupancy report (US08).
enum ReportRange {
  today('Today', 0),
  last7Days('7 days', 6),
  last30Days('30 days', 29);

  const ReportRange(this.label, this.daysBeforeToday);

  /// Label of the segmented control, as in the mockup.
  final String label;

  /// Days before today that belong to the period.
  final int daysBeforeToday;

  /// Inclusive `[start, end]` window of the report in local time.
  (DateTime start, DateTime end) interval(DateTime now) {
    final local = now.toLocal();
    final todayMidnight = DateTime(local.year, local.month, local.day);
    return (todayMidnight.subtract(Duration(days: daysBeforeToday)), local);
  }
}

/// One capacity snapshot reduced to a comparable value.
class OccupancySample {
  const OccupancySample({
    required this.occupancy,
    required this.at,
    this.zoneId,
  });

  /// Occupancy ratio between 0 and 1.
  final double occupancy;
  final DateTime at;

  /// `null` when the snapshot summarizes the whole tenant.
  final String? zoneId;
}

/// Average and peak of the samples that fall in the same hour of the day.
class HourOccupancy {
  const HourOccupancy({
    required this.hour,
    required this.average,
    required this.peak,
    required this.samples,
  });

  final int hour;
  final double average;
  final double peak;
  final int samples;
}

/// Average occupancy of one zone inside the period.
class ZoneOccupancy {
  const ZoneOccupancy({
    required this.zoneId,
    required this.average,
    required this.samples,
  });

  final String zoneId;
  final double average;
  final int samples;
}

/// Aggregated view of a parking facility for one period.
///
/// Values that the period cannot describe stay `null` or `0` instead of being
/// guessed, following the "no data available" scenario of US08.
class OccupancyReport {
  const OccupancyReport({
    required this.range,
    required this.start,
    required this.end,
    this.average,
    this.peak,
    this.peakAt,
    this.byHour = const [],
    this.zones = const [],
    this.completedGuestSessions = 0,
    this.noShows = 0,
    this.overstays = 0,
    this.incidents = 0,
  });

  final ReportRange range;
  final DateTime start;
  final DateTime end;

  /// Average occupancy of the period, or `null` without samples.
  final double? average;

  /// Highest sample of the period and when it happened, or `null`.
  final double? peak;
  final DateTime? peakAt;

  /// Samples grouped by hour of the day, sorted from 00:00 to 23:00.
  final List<HourOccupancy> byHour;

  /// Per zone averages, only for zones with samples.
  final List<ZoneOccupancy> zones;

  final int completedGuestSessions;
  final int noShows;
  final int overstays;
  final int incidents;

  /// Whether the period holds any record at all. US08 scenario 2: without
  /// records the report says so and infers nothing.
  bool get hasData =>
      average != null ||
      completedGuestSessions > 0 ||
      noShows > 0 ||
      overstays > 0 ||
      incidents > 0;

  /// Builds a report from raw samples and counters, discarding everything
  /// outside `[start, end]`.
  factory OccupancyReport.from({
    required ReportRange range,
    required DateTime now,
    required Iterable<OccupancySample> samples,
    int completedGuestSessions = 0,
    int noShows = 0,
    int overstays = 0,
    int incidents = 0,
  }) {
    final (start, end) = range.interval(now);
    final inRange = [
      for (final sample in samples)
        if (!sample.at.isBefore(start) && !sample.at.isAfter(end)) sample,
    ];

    final facilitySamples = inRange.where((sample) => sample.zoneId == null);
    final summarySamples = facilitySamples.isEmpty ? inRange : facilitySamples;

    double? average;
    double? peak;
    DateTime? peakAt;
    if (summarySamples.isNotEmpty) {
      var total = 0.0;
      var highest = -1.0;
      for (final sample in summarySamples) {
        total += sample.occupancy;
        if (sample.occupancy > highest) {
          highest = sample.occupancy;
          peakAt = sample.at;
        }
      }
      average = total / summarySamples.length;
      peak = highest < 0 ? null : highest;
    }

    final perHour = <int, List<double>>{};
    final perZone = <String, List<double>>{};
    for (final sample in summarySamples) {
      (perHour[sample.at.hour] ??= []).add(sample.occupancy);
    }
    for (final sample in inRange) {
      final zoneId = sample.zoneId;
      if (zoneId != null) (perZone[zoneId] ??= []).add(sample.occupancy);
    }

    final byHour = [
      for (final entry in perHour.entries)
        HourOccupancy(
          hour: entry.key,
          average: _mean(entry.value),
          peak: entry.value.reduce((a, b) => a > b ? a : b),
          samples: entry.value.length,
        ),
    ]..sort((a, b) => a.hour.compareTo(b.hour));

    final zones = [
      for (final entry in perZone.entries)
        ZoneOccupancy(
          zoneId: entry.key,
          average: _mean(entry.value),
          samples: entry.value.length,
        ),
    ]..sort((a, b) => a.zoneId.compareTo(b.zoneId));

    return OccupancyReport(
      range: range,
      start: start,
      end: end,
      average: average,
      peak: peak,
      peakAt: peakAt,
      byHour: byHour,
      zones: zones,
      completedGuestSessions: completedGuestSessions,
      noShows: noShows,
      overstays: overstays,
      incidents: incidents,
    );
  }

  static double _mean(List<double> values) =>
      values.fold<double>(0, (total, value) => total + value) / values.length;
}
