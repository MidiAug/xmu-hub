<div align="center">

<img src="assets/icon/app_icon.png" width="88" alt="鹭汐图标" />

# 鹭汐

**厦门大学第三方开源校园助手（`xmu-hub`）——围绕每日课程、学习任务与校园生活构建。**

Android / Windows　第三方开源项目，非学校官方应用。

[![Release](https://img.shields.io/github/v/release/MidiAug/xmu-hub?label=正式版)](https://github.com/MidiAug/xmu-hub/releases/latest)
[![Checks](https://github.com/MidiAug/xmu-hub/actions/workflows/checks.yml/badge.svg)](https://github.com/MidiAug/xmu-hub/actions/workflows/checks.yml)
[![Flutter](https://img.shields.io/badge/Flutter-3.47.9-02569B?logo=flutter&logoColor=white)](https://flutter.dev/)
[![License](https://img.shields.io/badge/License-AGPL--3.0-1C5FD4)](LICENSE)

**[下载最新版](https://github.com/MidiAug/xmu-hub/releases/latest)**　[更新记录](CHANGELOG.md)　[安装指南](https://midiaug.github.io/xmu-hub/install.html)　[反馈问题](https://github.com/MidiAug/xmu-hub/issues)

[界面预览](#界面预览) / [功能版图](#功能版图) / [下载安装](#下载安装) / [开发与构建](#开发与构建)

</div>

## 界面预览

移动端与桌面端统一围绕 **`今日` / `课表` / `待办` / `校园` / `我的`** 五大一级入口组织体验。以下图片使用当前 Flutter 页面与演示数据，不含真实账号信息。[预览生成方式](assets/screenshots/README.md)

### Windows 桌面工作台

侧栏直达今日概览、课表、作业待办与校园服务目录；桌面端支持课件公告双栏阅读、助教批量批改及窗口自适应布局。

![Windows 工作台预览](assets/screenshots/windows-rollcall.png)

<details open>
<summary><strong>作业待办、校园服务目录与学业工具</strong></summary>

| 作业与提交状态 | 校园服务目录 |
| :---: | :---: |
| ![作业页面组件预览，区分进行中与已截止，显示提交和成绩状态](assets/screenshots/windows-homework.png) | ![Windows 校园服务目录](assets/screenshots/windows-tools.png) |

| GPA 计算与模拟 | 课堂签到记录 |
| :---: | :---: |
| ![GPA 页面，按总绩点、学年、近学期或学期计算，并选择参与计算的课程](assets/screenshots/windows-gpa.png) | ![签到记录页面，按状态、类型和时间筛选](assets/screenshots/windows-history.png) |

</details>

### Android 随身端

手机底部提供今日、课表、待办、校园、我的五个核心入口及全局功能检索，深色与浅色主题自适应切换。

<table>
  <tr><th>课堂与今日概览</th><th>深色主题</th><th>作业待办与成绩</th></tr>
  <tr>
    <td align="center"><img src="assets/screenshots/android-rollcall.png" width="240" alt="手机今日与课堂界面" /></td>
    <td align="center"><img src="assets/screenshots/android-rollcall-dark.png" width="240" alt="手机深色模式界面" /></td>
    <td align="center"><img src="assets/screenshots/android-homework-native.png" width="240" alt="手机作业列表，显示进行中、已截止、提交状态和分数" /></td>
  </tr>
</table>

<details>
<summary>查看深色作业页</summary>

<img src="assets/screenshots/android-homework-native-dark.png" width="300" alt="深色模式作业页面" />

</details>

## 功能版图

| 领域 | 当前支持 |
| --- | --- |
| **今日与日程中枢** | 本地聚合当日/下一节课程、可信待办作业、近期考试与低电费轻提示；支持导出标准 `.ics` 日历文件。 |
| **课表、校历与地图** | 本周 / 学期课表、叠课查看、课程地点直连三校区地图与建筑档案；学年校历、教学周与学期进度。 |
| **畅课学习与签到** | 作业截止提醒、说明附件阅读与提交状态核对；按课程浏览章节课件与课程公告；数字、雷达与二维码手动签到及签到记录筛选（Windows 支持桌面二维码识别）。 |
| **成绩、考试与培养** | 本科与研究生双规则 GPA 计算及重修/新增课程模拟试算；本科考试时间地点与座位；本研培养方案完成进度；学术讲座参加记录与培养要求对照；开源学习资料库内置浏览。 |
| **校园卡、电费与后勤** | 校园卡余额、流水、月账单、免费米饭账单、挂失改密与充值收银台；宿舍个人房间与公共客厅免登录电费自动查询；智慧后勤原生报修、进度追踪与完工评价。 |
| **教室、班车与办事** | 厦大空教室、自习室、楼层查询与教室预约/教室码；思明 ↔ 翔安跨校区班车时刻与发车倒计时；财务待缴与历史缴费/票据入口；学工平台（`xmuxg`）申请进度与待办；校院公开通知聚合阅读与 36 项厦大办事指南。 |
| **助教中心** | 具备助教权限的账号自动展示：电脑端整班作业提交与成绩查看、行内打分、CSV 预览批量评分、选人或整班附件打包下载；整合研究生教务助教申请、考核与学分认定查询。 |
| **桌面网页与安全更新** | Windows 可在身份隔离的内置 WebView2 或系统浏览器打开校园网站；应用内检查 GitHub 正式版更新、自动核对大小与 SHA-256 后由用户确认安装。 |

所有远程模块均接入统一自适应缓存底座（先展示本机身份隔离缓存，再按新鲜度窗口静默刷新；网络或上游异常时保留旧数据并明确提示同步覆盖范围）。完整演进见 [更新记录](CHANGELOG.md)。

### 使用边界与数据安全

- **账号与隐私**：使用厦大统一身份认证直接连接学校各业务系统，无第三方中转后端；密码与令牌保存在操作系统安全存储中，绝不写入日志或外传。
- **公开版合规边界**：公开校园助手版本面向本人日常学习与生活服务，保留本人手动课堂签到（数字/雷达确认/扫码），默认不启用后台自动代签或跨设备凭据包流转，并拦截明文传输敏感设备密钥的请求。
- **权限与范围**：课程、成绩、考试、助教与学工财务等数据的可读范围取决于当前登录账号在学校系统的实际权限；地图瓦片缓存不等同于完整离线地图。

## 下载安装

**[前往最新正式发布页](https://github.com/MidiAug/xmu-hub/releases/latest)**，按设备选择安装包：

| 平台 | 文件后缀 | 安装方式 |
| --- | --- | --- |
| Android | `-android.apk` | 下载到手机后按系统提示安装，首次可能需要允许当前来源安装应用。 |
| Windows x64 安装版 | `-windows-x64-setup.exe` | 按向导安装到当前用户目录，适合日常使用、系统通知与应用内更新。 |
| Windows x64 便携版 | `-windows-x64.zip` | 完整解压后运行 `xmu_hub.exe`，保留同目录 DLL 与 `data` 文件夹。 |

`-android-preview.apk` 为 GitHub Actions 自动构建的预览版（包名 `io.github.midiaug.xmu_hub.preview`），与正式版（`io.github.midiaug.xmu_hub`）独立并存、不共享登录数据；日常使用请下载不含 `preview` 的正式 APK。iOS、macOS 和 Linux 保留工程配置，暂无正式安装包。

> **自旧版 `厦大签到 (xmu-rollcall)` 迁移提示**：升级为「鹭汐 (`xmu-hub`)」后已切换为全新应用包名与安装目录，请先从发布页下载新版安装并重新登录，确认无误后可直接卸载旧版应用。

### 应用内更新

- **Windows**：启动及回到前台时按间隔静默检查正式 Release，下载并完成 SHA-256 校验后提示，确认后自动等待旧进程退出并启动安装向导；也可在「我的 → 关于」手动检查或切换下载加速线路。
- **Android**：在「我的 → 关于」检查、下载并校验签名与构建号兼容性后唤起系统安装器覆盖升级。

## 开发与构建

开发基线：**Flutter 3.47.9 / Dart 3.13.7**。Android 构建需 Android SDK & JDK 17；Windows 构建需 Visual Studio C++ 桌面开发工具。

```powershell
git clone https://github.com/MidiAug/xmu-hub.git
cd xmu-hub

# 使用与锁文件一致的镜像包源
$env:PUB_HOSTED_URL = 'https://pub.flutter-io.cn'
flutter pub get --enforce-lockfile
flutter run -d windows
# 或连接 Android 设备运行：flutter run
```

<details>
<summary><strong>打包、质量门禁与发布流程</strong></summary>

打包脚本将构建产物输出到 `dist/`：

```powershell
pwsh -File scripts/package-android.ps1 -NoPub
pwsh -File scripts/package-windows.ps1 -NoPub

flutter analyze --no-pub
flutter test --no-pub
```

Windows 安装包构建另需 NSIS（缺少时脚本会自动拉取并校验便携版工具）。Android 正式签名配置与自动化发布流详见 [CI/CD 文档](.github/CI_CD.md)。本机日常校验请附加 `--no-pub` 以保护 `pubspec.lock`。

</details>

## 许可与致谢

本项目采用 [GNU AGPL-3.0](LICENSE) 开源，由 [MidiAug](https://github.com/MidiAug) 独立开发维护，与厦门大学及畅课（TronClass）官方无隶属关系。使用时请遵守学校相关网络与教学管理规定。
