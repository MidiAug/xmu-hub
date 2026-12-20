import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_hub/app/app_page_routes.dart';
import 'package:xmu_hub/app/app_service_symbol.dart';
import 'package:xmu_hub/app/app_settings_glyph.dart';
import 'package:xmu_hub/app/chrome.dart';
import 'package:xmu_hub/core/theme/app_tokens.dart';
import 'package:xmu_hub/features/settings/about_page.dart';
import 'package:xmu_hub/features/update/app_update_controller.dart';

class AboutSettingsRow extends ConsumerWidget {
  const AboutSettingsRow({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(
      appUpdateControllerProvider.select((c) => c.update?.version.name),
    );
    final p = AppPalette.of(context);
    final touch = AppMobileUi.useTouchChrome(context);
    return SettingsRow(
      leading: touch
          ? const AppServiceSymbol(
              icon: CupertinoIcons.info_circle_fill,
              size: 30,
              tone: AppServiceTone.indigo,
            )
          : const AppSettingsGlyph(AppSettingsGlyphKind.info),
      title: '关于',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (version != null) ...[
            Semantics(
              label: '发现新版本 $version',
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: p.selected,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '有更新',
                  style: TextStyle(
                    color: p.primary,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          const Icon(AppIcons.right, size: 18),
        ],
      ),
      onTap: () => AppPageRoutes.push(context, const AboutPage()),
    );
  }
}
