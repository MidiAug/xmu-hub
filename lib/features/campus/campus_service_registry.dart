import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/core/config/app_capabilities.dart';
import 'package:xmu_hub/core/theme/app_icons.dart';
import 'package:xmu_hub/features/homework/homework_models.dart';
import 'package:xmu_hub/features/study_resources/study_resource_catalog.dart';
import 'package:xmu_hub/features/study_resources/study_resource_models.dart';

import 'campus_knowledge.dart';

bool get hasFocusTimer =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

sealed class CampusServiceAction {
  const CampusServiceAction();
}

enum CampusService implements CampusServiceAction {
  campusScheduleHub,
  campusAcademicHub,
  campusStudyHub,
  campusNoticesHub,
  rollcallHub,
  classrooms,
  lifeServices,
  logistics,
  finance,
  studentAffairs,
  academicProgress,
  campusGuides,
  studyResources,
  focusTimer,
  agenda,
  notices,
  courseware,
  shuttle,
  gpaSimulator,
  campusCalendar,
  lectures,
  accountCampusAtlas,
  exam,
  gpa,
  savedLocations,
  monitorSettings,
  homeworkHub,
  history,
  notificationSettings,
  settingsAssist,
}

final class HomeworkDetailAction extends CampusServiceAction {
  const HomeworkDetailAction(this.item);
  final HomeworkItem item;
}

final class TimetableAction extends CampusServiceAction {
  const TimetableAction(this.scope);
  final int? scope;
}

final class GuideAction extends CampusServiceAction {
  const GuideAction(this.guide);
  final CampusGuide guide;
}

final class RepositoryAction extends CampusServiceAction {
  const RepositoryAction(this.item);
  final StudyResourceItem item;
}

typedef CampusServiceBuilder = Widget Function(CampusServiceAction action);

final campusServiceBuilderProvider = Provider<CampusServiceBuilder>(
  (ref) => throw StateError('Campus service routes must be bound at startup'),
);

class ServiceDescriptor {
  const ServiceDescriptor(
    this.title,
    this.description,
    this.keywords,
    this.icon, {
    this.action,
    this.url,
    this.help = '',
  }) : assert((action == null) != (url == null));
  final String title, description, keywords, help;
  final IconData icon;
  final CampusServiceAction? action;
  final String? url;
}

List<ServiceDescriptor> campusSearchFeatures(
  int? scope, {
  AppCapabilities capabilities = kPublicCampusEdition
      ? const AppCapabilities.publicCampus()
      : const AppCapabilities.internalFull(),
}) => [
  if (hasFocusTimer)
    const ServiceDescriptor(
      '专注计时',
      '专注与休息倒计时，查看今日专注记录',
      '专注 计时 番茄钟 番茄时钟 自习 倒计时 休息 严格模式 学霸模式 锁机 屏幕固定 pomodoro focus',
      AppIcons.serviceFocus,
      action: CampusService.focusTimer,
    ),
  ServiceDescriptor(
    '日程与时间',
    '近期日程 DDL、考试安排与学年校历',
    '日程 时间 DDL 考试 校历 教学周 ICS',
    AppIcons.serviceAgenda,
    action: CampusService.campusScheduleHub,
  ),
  ServiceDescriptor(
    '学业档案',
    '成绩 GPA、培养进度与学术讲座',
    '学业档案 GPA 绩点 成绩 打印成绩单 培养进度 学分 学术讲座',
    AppIcons.serviceProgress,
    action: CampusService.campusAcademicHub,
  ),
  ServiceDescriptor(
    '课程与资料',
    '畅课课件讲义与开源学习资料',
    '课程 资料 课件 讲义 开源 往年卷 笔记',
    AppIcons.serviceCourseware,
    action: CampusService.campusStudyHub,
  ),
  ServiceDescriptor(
    '通知与公告',
    '校院公开通知与畅课课程公告',
    '通知 公告 校内通知 课程公告 教务处 学院',
    AppIcons.serviceNotices,
    action: CampusService.campusNoticesHub,
  ),
  ServiceDescriptor(
    '课堂签到',
    '本人课堂数字、二维码与雷达签到',
    '课堂签到 上课签到 数字签到 二维码签到 扫码签到 雷达签到',
    AppIcons.rollcallSelected,
    action: CampusService.rollcallHub,
  ),
  ServiceDescriptor(
    '厦大教室',
    '预约、自习、讲座与教室服务',
    '厦大教室 座位预约 研讨室预约 自习 找空教室 讲座 楼层 教室介绍 失物招领 意见建议',
    AppIcons.building,
    action: CampusService.classrooms,
  ),
  ServiceDescriptor(
    '生活服务',
    '校园卡、账单与宿舍电费',
    '小灵龙 生活服务 校园卡 补办校园卡 余额 充值 使用记录 流水 账单 免费米饭 电费 宿舍电费 挂失 查询密码',
    AppIcons.serviceCard,
    action: CampusService.lifeServices,
  ),
  ServiceDescriptor(
    '后勤报修',
    '我的报修、处理进度与意见反馈',
    '智慧后勤 报修 后勤 宿舍维修 水电维修 工单 维修进度 投诉 建议 咨询 表扬 后勤消息',
    AppIcons.building,
    action: CampusService.logistics,
  ),
  ServiceDescriptor(
    '财务缴费',
    '学宿费待缴、已缴记录与银行交易流水',
    '财务 缴费 交学费 交住宿费 欠费 账单 电子票据 银行交易 cwcxsjf',
    AppIcons.serviceFinance,
    action: CampusService.finance,
    help: '只读查询当前应缴费用、历史已交费记录与银行交易流水；实际缴费与电子票据查看跳转官方缴费平台。',
  ),
  ServiceDescriptor(
    '学工办事',
    '我的申请进度、待办事项与快捷服务',
    '学工 办事 申请 审批 进度 待办 消息盒子 勤工助学 心理预约 i签到 xmuxg',
    AppIcons.serviceStudentAffairs,
    action: CampusService.studentAffairs,
    help: '连接学工平台查看本人提交的申请审批进度、待办任务与可见服务入口，支持直达消息盒子。',
  ),
  ServiceDescriptor(
    '培养完成情况',
    '本研要求学分与完成进度',
    '培养完成 学业完成 学分进度 毕业学分 已获学分 尚缺学分',
    AppIcons.serviceProgress,
    action: CampusService.academicProgress,
    help: '按当前账号连接本科或研究生教务，查看要求、完成与尚缺学分。已选学分与已完成学分分别列示。',
  ),
  ServiceDescriptor(
    '厦大指南',
    '学校平台知识、办事与快捷入口',
    '指南 百科 平台导航 校园知识 常用网站 办事指南',
    AppIcons.serviceGuides,
    action: CampusService.campusGuides,
  ),
  ServiceDescriptor(
    '学习资料',
    '开源课程笔记、历年真题与论文模板',
    '学习资料 开源 课程资料 往年卷 历年真题 试卷 笔记 课件 软工 计科 XMU_SeLearning XMU-Helper LaTeX 模板',
    AppIcons.serviceStudyResources,
    action: CampusService.studyResources,
    help: '汇集厦大社区维护的开源学习资料仓库，支持按学院/专业优先推荐、内置目录树浏览与加速打开下载。',
  ),
  ServiceDescriptor(
    '日程与 DDL',
    '课表、作业、考试统一时间轴与 ICS 导出',
    '日程 DDL 截止时间 时间轴 日历 导出 ICS 待办 近期安排',
    AppIcons.serviceAgenda,
    action: CampusService.agenda,
    help: '纯本地聚合已有课表、作业、考试与电费提醒，不增加额外请求，支持导出标准 .ics 日历文件。',
  ),
  ServiceDescriptor(
    '校内通知',
    '教务处、研究生院、学生处与本院公告聚合',
    '通知 公告 教务处 研究生院 学生处 学院 评教 奖学金 离留校 医保 开题',
    AppIcons.serviceNotices,
    action: CampusService.notices,
    help: '按学籍自动订阅对应校级与学院公开通知源，桌面支持双栏阅读正文与跳转原文。',
  ),
  ServiceDescriptor(
    '课件与公告',
    '畅课课程课件、章节资料与课程公告',
    '课件 资料 课程公告 讲义 PPT PDF 附件 下载 畅课 TronClass',
    AppIcons.serviceCourseware,
    action: CampusService.courseware,
    help: '复用畅课会话按课程查看章节课件与课程公告，支持搜索、在线预览与允许下载的文件保存。',
  ),
  ServiceDescriptor(
    '跨校区班车',
    '思明与翔安校区班车路线、站序与倒计时',
    '班车 校车 思明 翔安 东区线 前埔线 时刻表 倒计时 出行 交通',
    AppIcons.serviceShuttle,
    action: CampusService.shuttle,
    help: '查看思明与翔安往返参考班次、下一班倒计时、站点序列及学生乘车须知。',
  ),
  ServiceDescriptor(
    'GPA 模拟试算',
    '模拟重修改分与新增预计课程的绩点变化',
    'GPA 模拟 试算 绩点预测 重修 保研 成绩模拟',
    AppIcons.calculator,
    action: CampusService.gpaSimulator,
    help: '沿用当前账号的本研绩点口径，支持临时修改已有课程或添加预计课程对比 GPA 增量。',
  ),
  for (final repo in studyResourceCatalog)
    ServiceDescriptor(
      repo.title,
      '${repo.departmentLabel} ${repo.fullName}',
      repo.searchText,
      AppIcons.serviceStudyResources,
      action: RepositoryAction(repo),
    ),
  ServiceDescriptor(
    '学年校历',
    '学期安排与教学周',
    '校历 学年 秋季 春季 小学期 短学期 教学周',
    AppIcons.calendar,
    action: CampusService.campusCalendar,
    help: '按已维护的学年与学期查看月历和教学周，具体安排以学校公布校历为准。',
  ),

  ServiceDescriptor(
    '学术讲座',
    '已参加的讲座记录与培养要求',
    '信息学院 讲座 学术活动 完成情况',
    AppIcons.calendar,
    action: CampusService.lectures,
  ),
  ServiceDescriptor(
    '校园地图',
    '三个校区的楼群、楼宇与分区',
    '地图 校园 楼群 楼宇 分区 思明 翔安 漳州',
    AppIcons.map,
    action: CampusService.accountCampusAtlas,
    help: '按校区和目录浏览已维护的地点，支持楼名、别名搜索和分区定位；这里仅浏览，不修改个人地点。',
  ),
  ServiceDescriptor(
    '考试安排',
    '本学期未安排、未考试和已考试',
    '期末 考试 考场 考试安排 座位',
    AppIcons.calendar,
    action: CampusService.exam,
    help: '查看当前账号的本学期本科考试，先显示本地数据并按日期判断是否核对教务。可手动更新；已考试只表示安排时间已过。',
  ),
  ServiceDescriptor(
    'GPA 计算器',
    '成绩、学年与学期绩点',
    '绩点怎么算 成绩学分 GPA计算器',
    AppIcons.calculator,
    action: CampusService.gpa,
    help: '打开后读取当前账号的成绩。选择总绩点、学年或学期范围，并按需勾选课程。没有已发布成绩时会显示空态，计算规则可在页面底部查看。',
  ),
  ServiceDescriptor(
    '本学期课表',
    '查看课程时间与上课地点',
    '课程 课表 学期 开学时间',
    AppIcons.calendar,
    action: TimetableAction(scope),
    help: '在课表中切换本周和学期视图。点击课程查看时间、教师与教室；已定位的教室可继续查看地图。',
  ),
  ServiceDescriptor(
    '地点管理',
    '绑定、校正课程的上课位置',
    '地点 定位不准 地图 教室 校区',
    AppIcons.location,
    action: CampusService.savedLocations,
    help: '选择待定位或待校正的课表地点，在地图上标记位置并保存。地点名称沿用课表，绑定按当前账号保存。',
  ),
  if (capabilities.backgroundMonitor)
    ServiceDescriptor(
      '自动检测设置',
      '设置检测范围与签到规则',
      '自动签到 签到 自动检测 位置签到',
      AppIcons.detect,
      action: CampusService.monitorSettings,
      help: '先检查检测时段和当前账号的规则，再返回签到页启动检测。检测运行时可从顶区停止。自动签到规则需要另行配置，普通签到仍有确认步骤。',
    ),
  ServiceDescriptor(
    '作业',
    '查看进行中作业与作业详情',
    '作业 附件 截止时间',
    AppIcons.homework,
    action: CampusService.homeworkHub,
    help: '进入作业页切换进行中或已截止。点击具体作业查看说明、附件与提交状态。当前客户端不提供作业提交。',
  ),
  ServiceDescriptor(
    '签到记录',
    '查看当前账号的签到历史',
    '签到历史 签到记录 未签到',
    AppIcons.history,
    action: CampusService.history,
    help: '记录页提供课程、日期和签到状态筛选。下课不代表签到成功，请以平台记录中的状态为准。',
  ),
  if (capabilities.backgroundMonitor)
    ServiceDescriptor(
      '后台提醒',
      '检查锁屏提醒与通知权限',
      '通知 收不到提醒 后台提醒',
      AppIcons.notification,
      action: CampusService.notificationSettings,
      help: '按页面提示检查通知与后台运行相关设置。不同安卓系统的入口不同，实际授权状态以系统显示为准。',
    ),
  if (capabilities.assistIdentities)
    ServiceDescriptor(
      '协助同学',
      '管理导入的协助身份',
      '切换账号 协助同学 身份 导入',
      AppIcons.assist,
      action: CampusService.settingsAssist,
      help: '在此导入或管理协助身份，再从签到页姓名入口切换。课程、作业和地点始终按当前账号读取。',
    ),
];

List<ServiceDescriptor> get campusSearchGuides => [
  for (final guide in campusGuides)
    ServiceDescriptor(
      guide.title,
      guide.summary,
      guide.id == 'academic-undergraduate-proof'
          ? '打印成绩单 ${guide.searchText}'
          : guide.searchText,
      AppIcons.document,
      action: GuideAction(guide),
    ),
  const ServiceDescriptor(
    '学校信息门户',
    '前往厦大官方服务入口办理',
    '办事 证明 门户 服务大厅',
    AppIcons.tools,
    url: 'https://i.xmu.edu.cn/',
  ),
];
