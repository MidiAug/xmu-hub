# 畅课 / TronClass 助教作业补交协议观察

本文件记录从授权助教网页操作抓包中提炼的**作业补交设置与只读查询**协议，供 `xmu-hub` 助教中心后续评估与复用。所有业务 ID、学生信息、Cookie 与真实课程数据均已脱敏。

## 1. 采集溯源（2026-12-18）

- **主机**：`https://lnt.xmu.edu.cn`
- **来源导出**：本机 Fiddler 文本导出（原文件已于归档核验后删除）
  - 原文件大小：`8,574,109` bytes
  - 原文件 SHA-256：`3ad1beabd37754e68c72938c32c617956161f27579455d924c710828f2559463`
  - 原文件修改时间：`2026-12-18T08:17:55+08:00`
  - 响应头 `Date` 范围：`Fri, 18 Dec 2026 00:16:42 GMT` ~ `Fri, 18 Dec 2026 00:17:41 GMT`
- **认证前提**：已通过统一身份认证登录畅课并持有有效会话 Cookie（请求头需含 `Cookie`、`Referer`、`Origin`）。

## 2. 补交核心接口（抓包观察）

### 2.1 查询作业已开启的补交记录（只读）

- **请求**：`GET /api/homework/{activityId}/make-up-records`
- **预检观察**：`OPTIONS` 仅允许 `GET, OPTIONS, HEAD`（不可直接对此路径 `POST`）。
- **响应**（`200 OK`, JSON）：
  ```json
  {
    "make_up_records": [
      {
        "student_id": 100001,
        "closed_time": "2026-12-20T15:59:00Z",
        "submitted": false,
        "created_at": "2026-12-18T00:19:00Z",
        "updated_at": "2026-12-18T00:19:00Z"
      }
    ]
  }
  ```
- **字段说明**：
  - `student_id` (`integer`)：学生内部用户 ID（可与 `GET /api/course/{courseId}/students` 关联）。
  - `closed_time` (`string`, ISO-8601 UTC)：该生补交窗口截止时间（例如 `2026-12-20T15:59:00Z` 对应北京时间 `2026-12-20 23:59:00`）。
  - `submitted` (`boolean`)：是否已在补交窗口内完成提交。

### 2.2 批量为未交学生开启补交（写操作）

- **请求**：`PUT /api/homework/{activityId}/make-up-homework`
- **请求体**（`application/json`）：
  ```json
  {
    "closed_time": "2026-12-20T15:59:00Z",
    "student_ids": [100001, 100002],
    "group_ids": [],
    "submission_ids": [],
    "homework_id": 999999
  }
  ```
- **参数说明**：
  - `closed_time` (`string`, 必填)：补交截止时间，ISO-8601 UTC 格式（网页端时间选择器为 5 分钟步进，后端同样接受精确到分钟如 `15:59:00Z`）。
  - `student_ids` (`integer[]`, 必填)：需要开启补交的学生 `student_id` 列表，支持单人或批量传入。
  - `group_ids` (`integer[]`)：小组作业场景的小组 ID 列表，个人作业传 `[]`。
  - `submission_ids` (`integer[]`)：关联提交 ID 列表，首次开启未交学生补交传 `[]`。
  - `homework_id` (`integer`, 必填)：与路径中的 `{activityId}` 一致。
- **响应**（`200 OK`, JSON）：
  ```json
  {
    "message": "已成功设定补交作业"
  }
  ```
- **实测核验**：已对 4 次已截止个人作业批量为未交学生执行 `PUT`，随后调用 `GET /api/homework/{activityId}/make-up-records` 逐人回读，所有目标 `student_id` 的 `closed_time` 均精确写入。

## 3. 同流程观测到的配套只读接口

| Method | 参数化路径 | 查询参数名 | 用途 |
| --- | --- | --- | --- |
| `GET` | `/api/course/{courseId}/students` | `ignore_avatar` | 获取在册学生列表（`id` / 姓名 / 学号映射，用于计算未交差集） |
| `GET` | `/api/courses/{courseId}/homework-activities` | `page`, `page_size` | 获取课程全部作业列表、截止时间 `end_time` 与提交/批改计数 |
| `GET` | `/api/activities/{activityId}` | `sub_course_id` | 单个作业详情（含 `is_closed`、`is_resubmit_open`、`need_make_up`、`late_submission_count`） |
| `GET` | `/api/homework/{activityId}/student-submissions` | `need_uploads_size` | 已提交学生摘要列表（含 `created_at`、`is_redo`、`is_resubmitted`、`instructor_score`） |
| `GET` | `/api/activities/{activityId}/students/{studentId}/submission_list` | — | 单名学生在该作业下的全部历史提交明细与附件列表 |
| `GET` | `/api/homework/{activityId}/resubmit-records` | — | 重交记录列表（`resubmit_records[]`） |
| `GET` | `/api/homework/{activityId}/redo-map` | — | 打回重做映射（`redo_map{}`） |
| `GET` | `/api/homework/{activityId}/score-distribution` | `conditions` | 作业分数分布统计 |
| `GET` | `/api/homework/{activityId}/duplicate-detect/task` | — | 查重任务状态 |
| `GET` | `/api/homework/{activityId}/duplicate-detect/rate` | — | 查重率结果 |
| `POST` | `/api/course/activities-read/{activityId}` | — | 页面进入时上报已读心跳（`201 Created`，请求体 `{}`） |

## 4. 实现建议

1. **未交名单计算**：先取 `/api/course/{courseId}/students` 当前在册学生集合，再减去 `/api/homework/{activityId}/student-submissions` 中的 `created_by.id`（避免已退课学生的历史提交干扰计数）。
2. **迟交/补交判定与打折**：`student-submissions` 与 `submission_list` 中的 `created_at`（UTC）大于作业 `end_time`（UTC）即可判定为逾期提交，也可结合 `make-up-records` 中的 `student_id` 精确识别补交学生。
3. **写操作护栏**：客户端如接入批量开启补交，必须展示“作业名 + 目标人数 + 截止时间（本地时区）”二次确认框，执行后立即调用 `GET /make-up-records` 回读校验，不可仅凭 HTTP 200 视为生效。
4. **登录频控注意**：自动化脚本复用同一会话，避免短时间内反复触发 `ids.xmu.edu.cn` 统一身份认证登录导致临时验证码/风控。

## 5. 尚未验证事项

- 小组作业开启补交时 `group_ids` 与 `student_ids` 的组合规则未实测。
- 撤销/关闭已开启的补交窗口，以及对已提交学生发起“重交（`resubmit`）/打回重做（`redo`）”的写接口未在本次抓包中触发。
- 不同助教权限配置（如课程未授予助教“作业设置”权限）下的 HTTP 错误码未实测。
