"""Build the public project site using only the Python standard library."""
import argparse
import html
import json
import shutil
from pathlib import Path
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[1]
REPO = "https://github.com/MidiAug/xmu-hub"
PAGES = {
    "index.html": ("鹭汐（xmu-hub）｜厦门大学第三方开源校园助手", "MidiAug 独立维护的厦门大学第三方开源跨平台校园助手（Android 与 Windows）。聚合今日日程、课表、畅课作业课件、GPA 计算模拟、考试培养进度、校园卡电费、教室预约、智慧后勤、班车地图与助教中心。"),
    "install.html": ("下载安装鹭汐｜Android 与 Windows 安装指南", "鹭汐（xmu-hub）安装指南：从 GitHub Release 下载 Android APK、Windows 安装程序或便携 ZIP，了解应用内更新、签名与校验步骤。"),
    "faq.html": ("鹭汐常见问题｜功能范围、账号安全与多端支持", "了解鹭汐（xmu-hub）的适用范围、Android 与 Windows 支持、本机安全存储、学业与校园生活服务边界及问题反馈方式。"),
    "privacy.html": ("账号与数据说明｜鹭汐第三方开源校园助手", "了解 MidiAug 独立维护的鹭汐网站与客户端的数据边界、统一身份认证直连机制、本机安全凭据存储、更新校验和问题反馈规范。"),
}

SCREENSHOTS = (
    "windows-today.png",
    "windows-tools.png",
    "windows-gpa.png",
    "android-today.png",
    "android-study.png",
    "android-timetable.png",
)

OBSOLETE_SCREENSHOTS = (
    "windows-rollcall.png",
    "android-rollcall.png",
    "android-homework.png",
    "android-homework-native.png",
    "android-homework-native-dark.png",
    "android-homework-dark.png",
)


def build(base_url: str) -> Path:
    parts = urlsplit(base_url)
    if parts.scheme != "https" or not parts.netloc or parts.query or parts.fragment:
        raise ValueError("base-url must be an absolute HTTPS URL without query or fragment")
    base_url = base_url.rstrip("/") + "/"
    output = ROOT / "build" / "site"
    output.mkdir(parents=True, exist_ok=True)
    assets = output / "assets"
    assets.mkdir(exist_ok=True)
    shutil.copyfile(ROOT / "site" / "style.css", assets / "style.css")
    shutil.copyfile(ROOT / "site" / "motion.js", assets / "motion.js")
    shutil.copyfile(ROOT / "site/fonts/luxi-web.woff2", assets / "luxi-web.woff2")
    (assets / "rollcall-web.woff2").unlink(missing_ok=True)
    shutil.copyfile(ROOT / "site/fonts/OFL.txt", assets / "font-OFL.txt")
    shutil.copyfile(ROOT / "assets/icon/app_icon.png", assets / "app_icon.png")
    for name in SCREENSHOTS:
        shutil.copyfile(ROOT / "assets/screenshots" / name, assets / name)
    for obsolete in OBSOLETE_SCREENSHOTS:
        (assets / obsolete).unlink(missing_ok=True)
    for filename, (title, description) in PAGES.items():
        url = base_url + ("" if filename == "index.html" else filename)
        data = {"@context": "https://schema.org", "@type": "SoftwareApplication",
                "name": "鹭汐", "alternateName": "xmu-hub", "url": base_url,
                "description": PAGES["index.html"][1], "applicationCategory": "EducationalApplication",
                "operatingSystem": "Android, Windows", "license": REPO + "/blob/main/LICENSE",
                "sameAs": REPO, "downloadUrl": REPO + "/releases/latest",
                "author": {"@type": "Person", "name": "MidiAug", "url": "https://github.com/MidiAug"}}
        structured = json.dumps(data, ensure_ascii=False).replace("<", "\\u003c") if filename == "index.html" else ""
        head = f'''<meta name="description" content="{html.escape(description, quote=True)}">
<link rel="canonical" href="{html.escape(url, quote=True)}">
<meta property="og:type" content="website"><meta property="og:locale" content="zh_CN">
<meta property="og:title" content="{html.escape(title, quote=True)}">
<meta property="og:description" content="{html.escape(description, quote=True)}">
<meta property="og:url" content="{html.escape(url, quote=True)}">
<meta property="og:image" content="{html.escape(base_url, quote=True)}assets/windows-today.png">
<meta name="twitter:card" content="summary_large_image">'''
        if structured:
            head += f'\n<script type="application/ld+json">{structured}</script>'
        nav = ''.join(f'<a href="{name}"' + (' aria-current="page"' if name == filename else '') + f'>{label}</a>'
                      for name, label in (("index.html", "概览"), ("install.html", "安装"), ("faq.html", "常见问题")))
        body = (ROOT / "site" / filename).read_text(encoding="utf-8")
        page = f'''<!doctype html>
<html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>{html.escape(title)}</title>{head}
<meta name="color-scheme" content="light"><meta name="theme-color" content="#ffffff"><link rel="icon" href="assets/app_icon.png">
<link rel="stylesheet" href="assets/style.css"><script src="assets/motion.js" defer></script></head><body>
<a class="skip" href="#main">跳到正文</a>
<header><div class="nav wrap"><a class="brand" href="index.html"><img src="assets/app_icon.png" width="32" height="32" alt="">鹭汐</a><nav aria-label="主导航">{nav}<a class="nav-source" href="{REPO}">GitHub</a></nav></div></header>
<div class="identity-bar">MidiAug 第三方开源项目，非学校官方应用。<a href="privacy.html">账号与数据说明</a></div>
<main id="main">{body}</main>
<footer><div class="wrap"><div class="footer-inner"><span>鹭汐 / xmu-hub</span><div class="footer-links"><a href="privacy.html">账号与数据</a><a href="{REPO}/blob/main/LICENSE">AGPL-3.0 许可</a><a href="{REPO}/issues">反馈问题</a></div></div><p class="footer-note">由 <a href="https://github.com/MidiAug">MidiAug</a> 独立维护，与厦门大学及 TronClass 官方无隶属关系。本站不提供校园账号登录或凭证上传。请遵守学校规定。</p></div></footer>
</body></html>\n'''
        (output / filename).write_text(page, encoding="utf-8")
    locations = [base_url + ("" if p == "index.html" else p) for p in PAGES]
    (output / "sitemap.xml").write_text('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n' +
        ''.join(f'<url><loc>{html.escape(url)}</loc></url>\n' for url in locations) + '</urlset>\n', encoding="utf-8")
    # Only a domain-root robots.txt is effective. Project sites use the root hub's policy.
    if not parts.path.strip("/"):
        (output / "robots.txt").write_text(f'User-agent: *\nAllow: /\n\nSitemap: {base_url}sitemap.xml\n', encoding="utf-8")
    else:
        (output / "robots.txt").unlink(missing_ok=True)
    (output / ".nojekyll").touch()
    print(f"Built {len(PAGES)} pages in {output} (canonical base: {base_url})")
    return output


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base-url", default="https://midiaug.github.io/xmu-hub/")
    build(parser.parse_args().base_url)
