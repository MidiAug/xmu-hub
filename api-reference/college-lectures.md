# 学院活动与讲座平台 (`unify.xmu.edu.cn`)

2026-11-26 信息学院讲座抓包观察记录（整理落盘于 2026-12-20）。仅保留端点路径、认证边界与脱敏字段结构，不含任何个人身份、手机号、Token 或 Cookie。

## 1. 认证与接入边界

- 入口经短链跳转至微信 OAuth 登录：`GET /uc/wechatlogin?code=<placeholder>&state=<placeholder>`，依赖微信授权与服务端 `Cookie` / `userInfo.token`，**不走统一身份认证（IDS）**。
- **接入结论**：全校研究生/本科生学术讲座已通过 IDS 原生接入现有「学术讲座」模块；学院级微信活动平台（`unify.xmu.edu.cn`）因强依赖微信 OAuth 授权，不建议在无微信登录态下强行接入原生接口。

## 2. 观察到的只读端点与结构

| 能力 | 方法与路径 | 脱敏响应结构 |
| --- | --- | --- |
| 基础配置与登录态 | `POST /api/config/GetBasicConfig` | `{ success: bool, msg: str, info: { title, subtitle, avatar, nmsOpen }, userInfo: { isLogined, token, userType, ... } }` |
| 资讯文章列表 | `POST /api/cms/getArticles` | `{ success, page, pageSize, totalRow, data: [{ ID, Topic, Author, ReleaseTime, CategoryName, Abstract, TopMost, IsDisplay, IsOutLink, ... }] }` |
| 申请状态检查 | `POST /api/ywck/GetApplicationStatus` | `{ success: bool, msg: str, allowApplicate: bool }` |
| 我的报名记录 | `POST /api/activity/MySignUp` | `{ success, msg, page, pageSize, totalRow, successCount, delay: { total, delay, penalty, signInSuccessTime, miss }, data: [...] }` |
| 我的签到记录 | `POST /api/activity/MySignIn` | `{ success, msg, page, pageSize, totalRow, successCount, delay: {...}, data: [{ ActivityCategoryId, ... }] }` |
| 用户活动分类与冲突 | `POST /api/activity/GetUserActivityCategory` | `{ success, msg, hasConflict, conflicts, delay, isSignUp, signUpCount, data: { ID, ParentId, Level, ... } }` |
