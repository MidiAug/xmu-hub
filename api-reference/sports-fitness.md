# 厦大体育与体测平台 (`xdty.xmu.edu.cn`)

2026-12-02 抓包观察记录（整理落盘于 2026-12-20）。仅保留端点路径、认证边界与脱敏字段结构，不含任何个人身份、成绩数值、Cookie、Token 或签名值。

## 1. 认证与接入边界

- 宿主为乐跑/体育 H5 体系（`https://xdty.xmu.edu.cn`），**并非标准统一身份认证（IDS CAS）**。
- H5 入口页与登录校验依赖微信小程序/乐跑客户端签发的 query 签名参数：`card_id`, `course_id`, `login_type`, `nonce`, `school_id`, `sign`, `student_num`, `timestamp`, `token`, `type`, `uid`, `user_type`。
- 校验通过后依赖服务端 `Cookie` 维持后续只读查询会话。
- **接入结论**：在未取得微信/乐跑签发 `token` 与 `sign` 的前提下，无法仅凭 IDS 账号在原生客户端后台静默拉取体测数据；若后续需要入口，仅可提供外链/小程序引导或文档说明。

## 2. 观察到的只读端点与结构

| 能力 | 方法与路径 | 说明与脱敏响应结构 |
| --- | --- | --- |
| 小程序首页与模块 | `POST /v3/api.php/WpLogin/getSchoolInfo`<br>`POST /v3/api.php/WpIndex/index`<br>`POST /v3/api.php/Message/unreadMessageNumV220`<br>`POST /v3/api.php/Discover/getSubModuleV330` | 首页入口、未读数与子模块配置 |
| H5 登录态校验 | `POST /bdlp_h5_fitness_test/public/index.php/index/Index/checkLogin` | 携带上述签名 query 参数；返回 `{ status: int, info: str, data: list }` |
| 校级体测通知列表 | `POST /bdlp_h5_fitness_test/public/index.php/index/News/getSchoolNoticeList` | 返回 `{ status, info, data: [{ id, title, content_type, content, create_time, is_stick, read_num, pic_url }] }` |
| 通知详情 | `POST /bdlp_h5_fitness_test/public/index.php/index/News/getSchoolNoticeDetail` | 返回单条通知详情对象 |
| 体测预约计划 | `POST /bdlp_h5_fitness_test/public/index.php/index/fitness/getPlan`<br>`POST /bdlp_h5_fitness_test/public/index.php/index/fitness/getPlanByDate`<br>`POST /bdlp_h5_fitness_test/public/index.php/index/Appoint/getStudentClass` | 计划与场次 `{ plan_id, plan_name, plan_desc, plan_class: [{ plan_class_id, plan_class_name, location_id }], black_status }`、可约日期及个人预约记录 |
| 年度体测学年列表 | `POST /bdlp_h5_fitness_test/public/index.php/index/fitness/fitnessYear` | 返回 `{ status, data: { list: [{ id, school_id, year, year_num, name, checked }], env: {...} } }` |
| 年度体测成绩单 | `POST /bdlp_h5_fitness_test/public/index.php/index/Report/getStudentScore` | 返回 `{ status, info, data: { total_score, total_grade, report_type, report_desc, score_status, report_status, bmi_score, bmi_grade, ... } }` |
| 毕业体测结论 | `POST /bdlp_h5_fitness_test/public/index.php/index/Fitness/getXmGraduation` | 返回 `{ status, data: { name, level, grade } }` |
