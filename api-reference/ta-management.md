# 研究生助教管理协议观察（`zjglappxmu`）

2026-12-02 使用用户授权的研究生身份，在独立浏览器中对 `https://jw.xmu.edu.cn/gsapp/sys/zjglappxmu/*default/index.do` 执行只读采集。本文档仅记录脱敏后的接口路径、请求参数名与响应字段结构，不含任何个人学号、姓名、导师、联系方式、Cookie 或令牌。

## 1. 应用身份与会话复用

- **应用名**：`zjglappxmu`（页面标题：助教管理）
- **EMAP App ID**：`6913767517502359`
  - 入口与权限元数据：`GET /gsapp/sys/funauthapp/api/getAppConfig/zjglappxmu-6913767517502359.do`
  - 可复用现有 `AcademicSession.connect(uid, applicationId: '6913767517502359', ...)` 建立 `jw.xmu.edu.cn` 会话（需注意 `AcademicSession.persist` 当前 Cookie 路径为 `/gsapp/sys/wdkbapp/`，接入时核对跨应用 Cookie 复用或独立 path 兼容）。
- **注意**：`GET /gsapp/sys/zjglappxmu/config.do` 返回 `403`，配置与模型元数据由 `getAppConfig`、`POST *default/index.do` 与 `POST modules/<mod>.do` 提供。
- **角色权限**：本次采集为 `研究生组`；本科生或无权限身份访问时应按 `AcademicApplicationDenied` / 空态优雅降级，不阻塞 TronClass 助教批改。

## 2. 三大业务模块与只读接口

### 2.1 批次设置（申请/考核时间窗口）

- `POST /gsapp/sys/zjglappxmu/*default/index/pcsz_lbcx.do`（当前生效批次，1 行）
- `POST /gsapp/sys/zjglappxmu/modules/zjkhsq/pcsz_lbcx.do`（历史全部批次，11 行）
- `datas.pcsz_lbcx.rows[]` 字段：
  - `WID`（批次主键）、`XNXQDM`（如 `"20261"`）、`XNXQDM_DISPLAY`（如 `"2026-2027学年 秋季学期"`）、`XNXQMC`
  - `SQKSSJ` / `SQJSSJ`（助教申请起止日期）
  - `KHKSSJ` / `KHJSSJ`（助教考核起止日期）
  - `SQXZ`（申请须知）、`ZT` / `ZT_DISPLAY`（是否启用，`"1"` / `"是"`）

### 2.2 助教申请（`#/zjsq`）

#### (1) 我的申请
- `POST /gsapp/sys/zjglappxmu/modules/zjsq/zjsq_wdsq_lbcx.do`
- 返回：`datas.zjsq_wdsq_lbcx`（`totalSize`、`pageSize`、`rows[]`；本次观察 1 行）
- 行字段（16 个）：
  - 标识与批次：`WID`、`PCSZ_WID`、`XNXQDM`、`XNXQDM_DISPLAY`
  - 课程与班级：`KCDM`、`KCMC`、`BJDM`、`BJMC`、`GKCC`、`GKCC_DISPLAY`（如 `"本科课程"` / `"研究生课程"`）
  - 申请与审核：`SHZT`、`SHZT_DISPLAY`（如 `"审核通过"`）、`SQKSSJ`、`SQJSSJ`、`SQSJ`
  - 个人字段：`XH`（仅作身份核对，不展示冗余敏感信息）

#### (2) 可申请教学班（分页列表）
- `POST /gsapp/sys/zjglappxmu/modules/zjsq/zjsq_jxb_lbcx.do`
- 筛选项（`searchMeta`）：`PCSZ_WID`（批次）、`KCDM`、`KCMC`、`JXBSJLY`（教学班来源）、`KKDW`（开课单位）、`GKCC`（课程层次）
- 返回：`datas.zjsq_jxb_lbcx`（`totalSize: 1481`、`pageNumber`、`pageSize: 100`、`rows[]`）
- 行字段（20 个）：
  - `XNXQDM`、`XNXQDM_DISPLAY`、`PCSZ_WID`
  - `KKDW`、`KKDW_DISPLAY`、`GKCC`、`GKCC_DISPLAY`、`JXBSJLY`、`JXBSJLY_DISPLAY`
  - `KCDM`、`KCMC`、`BJDM`、`BJMC`、`KCXF`（学分）、`ZXS`（总学时）、`XKRS`（选课人数）
  - `RKJS`（任课教师）、`PKSJDD`（上课时间地点）
  - `SFSQ`（是否已申请，`"0"`/`"1"`）、`SQRS`（申请统计文案，如 `"已申请0 , 已通过0"`）

### 2.3 助教考核申请（`#/zjkhsq`）

- `POST /gsapp/sys/zjglappxmu/modules/zjkhsq/zjkhsq_lbcx.do`
- 返回：`datas.zjkhsq_lbcx`（`totalSize`、`rows[]`；本次观察 1 行）
- 核心展示字段（全表 56 字段中与业务直接相关）：
  - 课程与教学班：`WID`、`PCSZ_WID`、`XNXQDM`、`XNXQDM_DISPLAY`、`KKDW_DISPLAY`、`GKCC_DISPLAY`、`JXBSJLY_DISPLAY`、`KCDM`、`KCMC`、`BJDM`、`BJMC`、`KCXF`、`ZXS`、`XKRS`、`RKJS`、`PKSJDD`
  - 考核与审核：`KHKSSJ`、`KHJSSJ`、`SHZT`、`SHZT_DISPLAY`、`KHJG`、`KHJG_DISPLAY`、`RKJSKHPY`（任课教师考核评语）、`SJGZXS`（实际工作学时）、`ZYGZNR`（主要工作内容）、`BZ`
  - 认定信息：`SQRDLX` / `SQRDLX_DISPLAY`、`RDLX` / `RDLX_DISPLAY`、`RDLX2` / `RDLX2_DISPLAY`、`RDXF`（认定学分）

### 2.4 助教学分认定申请（`#/zjxfrdsq`）

- `POST /gsapp/sys/zjglappxmu/modules/zjxfrdsq/zjxfrdsqcx.do`
- 返回：`datas.zjxfrdsqcx`（本次观察 0 行，空态正常）
- 说明：因本次账号下无已提交记录，首期客户端应对 `rows` 字段做防御性解析并支持空态展示；待有非空样本后再补齐行字段细节。

### 2.5 辅助字典与流程状态（按需）

- 学年学期/批次字典：`GET /gsapp/code/e921afa5-e5e6-45e7-bf32-6500ce6be909.do`
- 教学班来源字典：`GET /gsapp/code/0250d62d-deff-4763-8de3-c1088ade6a12.do`（`本科课程` / `研究生课程`）
- 流程状态：`POST /gsapp/sys/stateapp/modules/showprocess/T_GG_ZTJ_LCSL_QUERY.do`（`LCDM="DZ_XMU_ZJGL_SQSHLC"`）

## 3. 首期只读范围建议

1. 首期严格**只读**（查看我的助教申请、助教考核状态与窗口期、学分认定记录，以及按需分页浏览/搜索可申请教学班），所有写入动作（提交申请、撤回、删除、免修申请）保留“在官方网页打开”入口，不冒然模拟未采集的写接口。
2. 与现有 `lib/features/ta_grading/`（TronClass 助教批改）共同收口到统一的**「助教中心」**模块中。
