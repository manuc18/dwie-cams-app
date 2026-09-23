import 'study_models.dart';

final class StudySchedule {
  StudySchedule(this.enrollment, this.protocol);

  final Enrollment enrollment;
  final StudyProtocolConfig protocol;

  DateTime get labDate => _dateOnly(enrollment.labDate);

  DateTime get startDate =>
      labDate.subtract(Duration(days: protocol.baselineDays));

  DateTime get endDate => labDate.add(Duration(days: protocol.followUpDays));

  int relativeDayAt(DateTime instant) =>
      _dateOnly(instant).difference(labDate).inDays;

  int ordinalDayAt(DateTime instant) =>
      relativeDayAt(instant) + protocol.baselineDays + 1;

  StudyPhase phaseAt(DateTime instant) {
    final relativeDay = relativeDayAt(instant);
    if (relativeDay < -protocol.baselineDays) {
      return StudyPhase.preStudy;
    }
    if (relativeDay < 0) {
      return StudyPhase.baseline;
    }
    if (relativeDay == 0) {
      return StudyPhase.lab;
    }
    if (relativeDay <= protocol.followUpDays) {
      return StudyPhase.followUp;
    }
    return StudyPhase.complete;
  }

  EmaWindow emaWindow(DateTime day, EmaPeriod period) {
    final date = _dateOnly(day);
    final start = period == EmaPeriod.morning
        ? protocol.morningStart
        : protocol.eveningStart;
    final end = period == EmaPeriod.morning
        ? protocol.morningEnd
        : protocol.eveningEnd;
    return EmaWindow(
      opensAt: DateTime(
        date.year,
        date.month,
        date.day,
        start.hour,
        start.minute,
      ),
      closesAt: DateTime(date.year, date.month, date.day, end.hour, end.minute),
    );
  }

  static DateTime _dateOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);
}
