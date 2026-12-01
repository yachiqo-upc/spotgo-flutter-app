class EmployeeAssignment {
  const EmployeeAssignment({
    required this.id,
    required this.spotId,
    required this.spotCode,
    required this.zoneId,
    required this.employee,
    required this.workerId,
    required this.days,
    required this.startMinute,
    required this.endMinute,
    required this.activeNow,
  });

  final String id;
  final String spotId;
  final String spotCode;
  final String zoneId;
  final String employee;
  final String workerId;
  final List<int> days;
  final int startMinute;
  final int endMinute;
  final bool activeNow;

  static const dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  String get dayLabel => days.map((day) => dayNames[day - 1]).join(', ');
}
