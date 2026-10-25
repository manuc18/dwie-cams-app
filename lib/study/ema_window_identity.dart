import 'study_models.dart';

/// The assessment window's day is distinct from the day a catch-up log is saved.
final class EmaWindowIdentity {
  const EmaWindowIdentity(this.date, this.relativeDay, this.period);
  final String date;
  final int relativeDay;
  final String period;

  static EmaWindowIdentity? fromEvent(StudyEvent event, DateTime labDate) {
    if (event.type != EventType.emaSubmitted &&
        event.type != EventType.emaMissed) {
      return null;
    }
    final period = event.payload['period'];
    if (period != 'morning' && period != 'evening') return null;
    final lab = DateTime.utc(labDate.year, labDate.month, labDate.day);
    final rawDate = event.payload['date'];
    DateTime? day;
    if (rawDate is String && RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(rawDate)) {
      final parsed = DateTime.tryParse('${rawDate}T00:00:00Z');
      if (parsed != null && dateToken(parsed) == rawDate) day = parsed;
    }
    final relative = event.type == EventType.emaMissed
        ? event.payload['relative_day']
        : null;
    day ??= DateTime.utc(
      lab.year,
      lab.month,
      lab.day + (relative is int ? relative : event.studyDay),
    );
    return EmaWindowIdentity(
      dateToken(day),
      day.difference(lab).inDays,
      period as String,
    );
  }

  static String dateToken(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}
