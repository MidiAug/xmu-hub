import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:xmu_hub/app/app_brand.dart';
import 'package:xmu_hub/app/app_settings_glyph.dart';
import 'package:xmu_hub/app/app_toast.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/features/update/app_update_section.dart';
import 'package:xmu_hub/features/update/github_update_service.dart';
import 'package:xmu_hub/features/update/app_update_controller.dart';

class AboutPage extends StatefulWidget {
  const AboutPage({super.key, this.updateService, this.updateController});
  final UpdateService? updateService;
  final AppUpdateController? updateController;
  static const repository = 'https://github.com/MidiAug/xmu-hub';

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  late final _package = PackageInfo.fromPlatform();

  Future<void> _openRepository() async {
    try {
      if (!await launchUrl(
        Uri.parse(AboutPage.repository),
        mode: LaunchMode.externalApplication,
      )) {
        throw StateError('无法打开链接');
      }
    } catch (_) {
      if (mounted) AppToast.show(context, '无法打开仓库地址，请复制后在浏览器中打开', error: true);
    }
  }

  Future<void> _copyRepository() async {
    await Clipboard.setData(const ClipboardData(text: AboutPage.repository));
    if (mounted) AppToast.show(context, '已复制仓库地址');
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return SubpageScaffold(
      title: '关于',
      body: AppPageViewport(
        maxWidth: AppLayout.readingMaxWidth,
        builder: (context, contentInsets) => ListView(
          padding:
              contentInsets +
              EdgeInsets.fromLTRB(
                AppSpace.pageXOf(context),
                AppDensity.isTouch(context) ? 20 : 18,
                AppSpace.pageXOf(context),
                AppSpace.xl,
              ),
          children: [
            _AboutBrandHero(package: _package, dark: dark),
            const SizedBox(height: 28),
            if (widget.updateController != null)
              AppUpdateSection(controller: widget.updateController)
            else if (widget.updateService != null)
              AppUpdateSection(package: _package, service: widget.updateService)
            else
              Consumer(
                builder: (context, ref, _) => AppUpdateSection(
                  controller: ref.watch(appUpdateControllerProvider),
                ),
              ),
            SettingsSection(
              header: '开源项目',
              children: [
                SettingsRow(
                  leading: const AppSettingsGlyph(AppSettingsGlyphKind.code),
                  title: 'GitHub 仓库',
                  subtitle: kAppRepoSlug,
                  subtitleMaxLines: 1,
                  onTap: _openRepository,
                  trailing: Tooltip(
                    message: '复制仓库地址',
                    child: OutlinedButton(
                      style: AppControlStyle.inlineOutlined(context),
                      onPressed: _copyRepository,
                      child: const Text('复制'),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 28),
            Column(
              children: [
                Text(
                  '厦门大学第三方开源校园助手',
                  textAlign: TextAlign.center,
                  style: AppTypography.caption.copyWith(
                    color: p.muted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '开源免费  凭据仅存于本地安全存储',
                  textAlign: TextAlign.center,
                  style: AppTypography.caption.copyWith(
                    color: p.muted.withValues(alpha: 0.72),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AboutBrandHero extends StatelessWidget {
  const _AboutBrandHero({required this.package, required this.dark});

  final Future<PackageInfo> package;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: Column(
        children: [
          Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: dark
                    ? Colors.white.withValues(alpha: 0.14)
                    : Colors.black.withValues(alpha: 0.06),
                width: 0.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? 0.36 : 0.08),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? 0.18 : 0.04),
                  blurRadius: 4,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(21),
              child: Image.asset(
                'assets/icon/app_icon.png',
                width: 84,
                height: 84,
                cacheWidth: 252,
                cacheHeight: 252,
                fit: BoxFit.cover,
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            kAppDisplayName,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
              color: p.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            kAppSubtitle,
            textAlign: TextAlign.center,
            style: AppTypography.body.copyWith(color: p.muted),
          ),
          const SizedBox(height: 12),
          FutureBuilder<PackageInfo>(
            future: package,
            builder: (context, info) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: p.surfaceBorder),
              ),
              child: Text(
                info.hasData
                    ? '版本 ${info.data!.version}'
                    : info.hasError
                    ? '版本信息暂不可用'
                    : '正在读取版本',
                style: AppTypography.caption.copyWith(
                  color: p.muted,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
