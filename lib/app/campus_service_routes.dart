import 'package:flutter/widgets.dart';
import 'package:xmu_hub/features/academic/academic_progress_page.dart';
import 'package:xmu_hub/features/agenda/agenda_page.dart';
import 'package:xmu_hub/features/campus/campus_calendar_page.dart';
import 'package:xmu_hub/features/campus/campus_guides_page.dart';
import 'package:xmu_hub/features/campus/hubs/campus_academic_hub_page.dart';
import 'package:xmu_hub/features/campus/hubs/campus_notices_hub_page.dart';
import 'package:xmu_hub/features/campus/hubs/campus_schedule_hub_page.dart';
import 'package:xmu_hub/features/campus/hubs/campus_study_hub_page.dart';
import 'package:xmu_hub/features/classrooms/classroom_page.dart';
import 'package:xmu_hub/features/courseware/courseware_page.dart';
import 'package:xmu_hub/features/exams/exam_page.dart';
import 'package:xmu_hub/features/finance/finance_page.dart';
import 'package:xmu_hub/features/focus/focus_page.dart';
import 'package:xmu_hub/features/grades/gpa_page.dart';
import 'package:xmu_hub/features/grades/gpa_simulator_page.dart';
import 'package:xmu_hub/features/history/history_page.dart';
import 'package:xmu_hub/features/homework/homework_detail_page.dart';
import 'package:xmu_hub/features/homework/homework_hub_page.dart';
import 'package:xmu_hub/features/lectures/lecture_page.dart';
import 'package:xmu_hub/features/lifestyle/life_services_page.dart';
import 'package:xmu_hub/features/location/account_campus_atlas_page.dart';
import 'package:xmu_hub/features/location/saved_locations_page.dart';
import 'package:xmu_hub/features/logistics/logistics_page.dart';
import 'package:xmu_hub/features/monitor/monitor_page.dart';
import 'package:xmu_hub/features/notices/notices_page.dart';
import 'package:xmu_hub/features/rollcall/rollcall_hub_page.dart';
import 'package:xmu_hub/features/schedule/courses_page.dart';
import 'package:xmu_hub/features/settings/notification_settings_page.dart';
import 'package:xmu_hub/features/settings/settings_assist_page.dart';
import 'package:xmu_hub/features/shuttle/shuttle_page.dart';
import 'package:xmu_hub/features/student_affairs/student_affairs_page.dart';
import 'package:xmu_hub/features/study_resources/study_repo_browser_page.dart';
import 'package:xmu_hub/features/study_resources/study_resources_page.dart';
import 'package:xmu_hub/features/campus/campus_service_registry.dart';

final campusServiceRoutes = campusServiceBuilderProvider.overrideWithValue(
  buildCampusService,
);

Widget buildCampusService(CampusServiceAction action) => switch (action) {
  CampusService.campusScheduleHub => const CampusScheduleHubPage(),
  CampusService.campusAcademicHub => const CampusAcademicHubPage(),
  CampusService.campusStudyHub => const CampusStudyHubPage(),
  CampusService.campusNoticesHub => const CampusNoticesHubPage(),
  CampusService.rollcallHub => const RollcallHubPage(),
  CampusService.classrooms => const ClassroomsPage(),
  CampusService.lifeServices => const LifeServicesPage(),
  CampusService.logistics => const LogisticsPage(),
  CampusService.finance => const FinancePage(),
  CampusService.studentAffairs => const StudentAffairsPage(),
  CampusService.academicProgress => const AcademicProgressPage(),
  CampusService.campusGuides => const CampusGuidesPage(),
  CampusService.studyResources => const StudyResourcesPage(),
  CampusService.focusTimer => const FocusPage(),
  CampusService.agenda => const AgendaPage(),
  CampusService.notices => const NoticesPage(),
  CampusService.courseware => const CoursewarePage(),
  CampusService.shuttle => const ShuttlePage(),
  CampusService.gpaSimulator => const GpaSimulatorPage(),
  CampusService.campusCalendar => const CampusCalendarPage(),
  CampusService.lectures => const LecturesPage(),
  CampusService.accountCampusAtlas => const AccountCampusAtlasPage(),
  CampusService.exam => const ExamPage(),
  CampusService.gpa => const GpaPage(),
  CampusService.savedLocations => const SavedLocationsPage(),
  CampusService.monitorSettings => const MonitorSettingsPage(),
  CampusService.homeworkHub => const HomeworkHubPage(),
  CampusService.history => const HistoryPage(),
  CampusService.notificationSettings => const NotificationSettingsPage(),
  CampusService.settingsAssist => const SettingsAssistPage(),
  HomeworkDetailAction(:final item) => HomeworkDetailPage(seed: item),
  TimetableAction(:final scope) => CoursesPage(assistUserId: scope),
  RepositoryAction(:final item) => StudyRepoBrowserPage(item: item),
  GuideAction(:final guide) => CampusGuidePage(guide: guide),
};
