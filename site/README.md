# 项目网站与搜索发现

网站地址：<https://midiaug.github.io/xmu-hub/>。公开介绍本站为“鹭汐（xmu-hub）— 厦门大学第三方开源校园助手”，说明覆盖的课程学业与校园生活服务、Android / Windows 支持及第三方开源身份。

## 构建与维护

```powershell
python scripts/build_site.py
python -m http.server 8765 --bind 127.0.0.1 --directory build/site
```

访问 `http://127.0.0.1:8765/` 检查概览、安装、FAQ 和账号与数据说明四页。Python 仅使用标准库，正文不依赖 JS。修改 `site/*.html`、`site/style.css` 或现有截图后重新构建；只将 `build/site` 的内容同步到本仓库的 `gh-pages` 发布分支。不要发布本项目整个根目录或 docs。

内容以根 `README.md`、`CHANGELOG.md` 和 `docs/FEATURE_TRACKING.md` 的当前范围为准，截图复用 `assets/screenshots/`。网站字体优先使用设备原生字体，缺少中文无衬线字体时回退到本站托管的 WOFF2 子集（`LuXi Web`，位于 `site/fonts/luxi-web.woff2`，许可证见 `site/fonts/OFL.txt`）。修改页面文案后可运行以下维护命令刷新字体子集：

```powershell
python -m pip install --target .tools/site-font fonttools brotli
python scripts/subset_site_font.py
```

更换域名或子路径时，使用 `python scripts/build_site.py --base-url https://example.com/path/`，所有 canonical、分享图与 sitemap 随构建更新。
