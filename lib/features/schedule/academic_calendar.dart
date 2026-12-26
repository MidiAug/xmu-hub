import 'package:xmu_hub/core/academic/academic_terms.dart';

export 'package:xmu_hub/core/academic/academic_terms.dart';

class AcademicCalendarUnavailable extends FormatException {
  const AcademicCalendarUnavailable(this.term) : super('请设置第一周起始日');
  final String term;
}

final _academicMondays = <String, DateTime>{
  for (final entry in academicTerms.entries) entry.key: entry.value.monday,
};
Map<String, DateTime> get academicMondays => _academicMondays;

// Display-only estimates for calendars not published/maintained yet. Never
// use these estimates to initiate automatic grade requests.
int defaultSemesterWeeks(String term) =>
    switch (term.length == 5 ? term[4] : '') {
      '1' => 18,
      '2' => 17,
      '3' => 3,
      _ => 18,
    };
int semesterWeeks(String term) =>
    academicTerms[term]?.weeks ?? defaultSemesterWeeks(term);

DateTime academicMonday(
  String term,
  int week,
  DateTime now, {
  DateTime? cached,
}) {
  final known = academicMondays[term];
  if (known != null) return known;
  if (cached != null) return cached;
  if (week < 2 || week > 30) {
    throw AcademicCalendarUnavailable(term);
  }
  return DateTime(
    now.year,
    now.month,
    now.day - (now.weekday - 1 + (week - 1) * 7),
  );
}
