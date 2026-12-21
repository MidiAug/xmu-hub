# 校内实验平台（EduCoder / 头歌实训）协议观察

本文件记录从授权助教网页操作抓包中提炼的校内实训/OJ 平台接口，覆盖课堂作业列表、学生实训作答查询、成绩导出以及**补交开关与扣分规则设置**。所有业务 ID、个人学号姓名、Cookie 与真实课程数据均已脱敏。

## 1. 采集溯源（2026-12-18）

- **主机**：`http://10.26.57.15`（校内实训平台，需校园网/校内可达环境）
- **来源导出**：本机 Fiddler 文本导出（原文件已于归档核验后删除）
  - 原文件大小：`485,092` bytes
  - 原文件 SHA-256：`059983af0a216c773cd48743436bb617aca058380879722f8bf8219597d5f34f`
  - 原文件修改时间：`2026-12-18T08:24:08+08:00`
  - 响应头 `Date` 范围：`Fri, 18 Dec 2026 00:20:40 GMT` ~ `Fri, 18 Dec 2026 00:23:52 GMT`
- **认证前提**：已登录实验平台并持有有效会话 Cookie；多数请求附带查询参数 `zzud`（当前登录用户标识）。

## 2. 补交与发布设置核心接口（抓包观察）

### 2.1 读取单个实验作业当前设置（只读，修改前必读）

- **请求**：`GET /api/homework_commons/{homeworkId}/settings.json`
- **查询参数**：`coursesId={courseIdentifier}&categoryId={homeworkId}&id={courseIdentifier}&zzud={userLogin}`
- **响应关键字段**（`200 OK`, JSON）：
  - 基本与状态：`course_id` (`integer`)、`homework_id` (`integer`)、`homework_name` (`string`)、`homework_status` (`string[]`，如 `["已截止"]` / `["补交中"]`)、`time_status` (`integer`，观察值 `5`=已截止，`2`=补交中)
  - 时间与补交：`unified_setting` (`boolean`)、`publish_time` (`string`, ISO-8601 `+08:00`)、`end_time` (`string`, ISO-8601 `+08:00`)、`allow_late` (`boolean`)、`unified_late` (`boolean`)、`late_time` (`string|null`)、`late_penalty` (`string|number`)、`penalty_type` (`integer`)
  - 关卡与评分：`challenge_settings` (`object[]`，含每关 `challenge_id` / `challenge_name` / `checked` / `challenge_score` / `challenge_exp` / `difficulty`)、`total_score` (`number`)、`eff_score` (`number`)、`work_efficiency` (`boolean`)、`shixun_evaluation` (`integer`)、`answer_open_evaluation` (`boolean`)、`answer_public` (`boolean`)、`score_open` (`boolean`)、`comment_public` (`boolean`)、`group_settings` (`object[]`)

### 2.2 更新补交开关、截止时间与迟交打折（写操作）

- **请求**：`POST /api/homework_commons/{homeworkId}/publish_setting.json?zzud={userLogin}`
- **请求体**（`application/json`，需完整携带原设置字段，**严禁省略 `challenge_settings`**）：
  ```json
  {
    "unified_setting": true,
    "publish_time": "2026-12-03T16:30:00.000+08:00",
    "end_time": "2026-12-10T17:30:00.000+08:00",
    "allow_late": true,
    "unified_late": true,
    "late_time": "2026-12-20 23:59",
    "late_penalty": 30,
    "penalty_type": 2,
    "challenge_settings": [
      {
        "challenge_id": 100001,
        "challenge_name": "示例关卡",
        "checked": true,
        "challenge_score": 25.0,
        "challenge_exp": 100,
        "challenge_exp_desc": 400,
        "difficulty": "简单"
      }
    ],
    "work_efficiency": false,
    "shixun_evaluation": 0,
    "answer_open_evaluation": true,
    "answer_public": true,
    "score_open": false,
    "comment_public": true,
    "total_score": 100,
    "eff_score": 0,
    "categoryId": "1000",
    "group_settings": [{}]
  }
  ```
- **关键参数说明**：
  - `allow_late` (`boolean`)：是否允许补交。
  - `unified_late` (`boolean`)：是否统一补交截止时间。
  - `late_time` (`string`)：补交截止时间，格式 `YYYY-MM-DD HH:MM`（北京时间；回读时后端返回 `YYYY-MM-DDTHH:MM:00.000+08:00`）。
  - `penalty_type` (`integer`)：迟交扣分方式——`1` 为按固定分值扣分，`2` 为按百分比扣分。
  - `late_penalty` (`integer`)：扣分数值；当 `penalty_type = 2` 且 `late_penalty = 30` 时，表示扣 30%（即补交成绩打 7 折）。
- **响应**（`200 OK`, JSON）：
  ```json
  {
    "status": 0,
    "message": "更新成功"
  }
  ```
- **实测核验**：已对 6 次已截止实训作业执行“先 `GET settings.json` → 仅修改补交字段 → `POST publish_setting.json` → 再 `GET settings.json` 回读”，全部由 `["已截止"]` 变为 `["补交中"]`，且每项作业的关卡数量与原配置完整保留。

## 3. 同平台观测到的其他功能入口

### 3.1 用户会话与课堂基础信息

| Method | 参数化路径 | 查询参数名 | 用途 |
| --- | --- | --- | --- |
| `GET` | `/api/users/get_user_info.json` | `course_id`, `school` | 当前登录用户信息与服务器当前时间 `now_time` |
| `GET` | `/api/users/get_navigation_info.json` | `course_id`, `school`, `zzud` | 平台导航入口配置 |
| `GET` | `/api/courses/{courseIdentifier}/top_banner.json` | `id`, `zzud` | 课堂顶部信息（课堂名、教师数、学生数、邀请码等） |
| `GET` | `/api/courses/{courseIdentifier}/left_banner.json` | `id`, `zzud` | 课堂左侧菜单结构 |
| `GET` | `/api/courses/{courseIdentifier}/assistant_permissions.json` | `course_id`, `zzud` | 当前账号在该课堂的助教权限清单 |
| `GET` | `/api/courses/{courseIdentifier}/teachers` | `homework_id`, `limit`, `zzud` | 课堂教师与助教列表 |
| `GET` | `/api/courses/{courseIdentifier}/all_course_groups.json` | `coursesId`, `homework_id`, `id`, `limit`, `page`, `zzud` | 课堂分班/分组列表 |
| `GET` | `/api/courses/{courseIdentifier}/informs.json` | `coursesId`, `id`, `zzud` | 课堂通知列表 |

### 3.2 实训作业列表、学生作答与成绩导出

| Method | 参数化路径 | 查询参数名 | 用途 |
| --- | --- | --- | --- |
| `GET` | `/api/courses/{courseIdentifier}/homework_commons/list.json` | `id`, `limit`, `status`, `type`, `zzud` | 课堂实训作业列表（`type=4` 为实训作业，含 `homework_id`、`end_time`、`allow_late`、`late_time`） |
| `GET` | `/api/courses/{courseIdentifier}/homework_commons.json` | `id`, `limit`, `order`, `status`, `type`, `zzud` | 作业列表（支持排序） |
| `GET` | `/api/shixun_homeworks/{homeworkId}/header_info.json` | `categoryId`, `zzud` | 单个实训作业头部信息 |
| `GET` | `/api/shixun_homeworks/{homeworkId}/student_works.json` | `page`, `limit`, `order`, `b_order`, `coursesId`, `categoryId`, `zzud` | 学生作答列表（含得分 `work_score` / `final_score`、完成关卡 `complete_info`、查重与耗时） |
| `GET` | `/api/homework_commons/{homeworkId}/group_settings_statistics.json` | `coursesId`, `id`, `zzud` | 分组统计信息 |
| `GET` | `/api/homework_commons/{homeworkId}/show_comment.json` | `coursesId`, `categoryId`, `id`, `limit`, `order`, `page_size`, `b_order`, `zzud` | 作业评论区 |
| `GET` | `/api/homework_commons/{homeworkId}/export_scores.json` | `b_order`, `categoryId`, `coursesId`, `export`, `limit`, `order`, `page`, `zzud` | 触发导出实训成绩 |
| `GET` | `/api/courses/{courseIdentifier}/export_records.json` | `export_types[]`, `page`, `per_page`, `zzud` | 查询异步导出任务列表 |
| `GET` | `/api/export_records/{exportId}.xlsx` | `id` | 下载导出的成绩工作簿 |

### 3.3 学生关卡与代码查看

| Method | 参数化路径 | 查询参数名 / 请求体键 | 用途 |
| --- | --- | --- | --- |
| `GET` | `/api/student_works/{workId}/query_game_url.json` | `zzud` | 获取单名学生实训作答跳转标识 |
| `GET` | `/api/tasks/{taskIdentifier}.json` | `homework_common_id`, `zzud` | 关卡任务详情 |
| `GET` | `/api/tasks/{taskIdentifier}/rep_content.json` | `homework_common_id`, `path`, `zzud` | 读取学生提交仓库中的指定源码文件内容 |
| `GET` | `/api/myshixuns/{shixunIdentifier}/challenges.json` | `zzud` | 实训关卡列表 |
| `POST` | `/api/myshixuns/{shixunIdentifier}/update_file.json` | body: `clear`, `content`, `evaluate`, `game_id`, `path`, `tab_type` | 实训在线编辑/评测保存文件（写操作，需注意权限与只读边界） |

## 4. 实现建议

1. **读-改-写闭环**：调用 `publish_setting.json` 时务必先 `GET settings.json` 完整读取当前作业配置，仅覆写补交相关字段（`allow_late` / `unified_late` / `late_time` / `late_penalty` / `penalty_type`），避免清空或错改 `challenge_settings` 关卡分值。
2. **回读校验**：每次 `POST` 成功后立刻再次 `GET settings.json`，核对 `homework_status` 变为 `["补交中"]` 且 `challenge_settings.length` 与修改前一致。
3. **内网边界**：该平台使用校内私有 IP（`10.26.57.15`）且为明文 HTTP，客户端接入时需明确仅在校内网/VPN 环境可用，并避免在不安全网络明文传输凭据。

## 5. 尚未验证事项

- 实验平台的登录认证流程（账号密码 / 厦大 SSO 跳转链）未包含在本次抓包中。
- 按分班差异化设置补交时间（`unified_late = false` 时的 `group_settings` 结构）未实测。
- 非助教角色（普通学生或无“作业设置”权限的助教）调用 `publish_setting.json` 的返回错误结构未实测。
