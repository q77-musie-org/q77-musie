# Reverie Reverie

五合一聚合音乐播放器：网易云音乐 · QQ音乐 · 酷狗音乐 · 汽水音乐 · 波点音乐。
苹果液态玻璃风格界面，网页套壳 iOS App，云端页面实时更新。

## 形态

- `docs/index.html` — 全部前端（单文件），由 GitHub Pages 托管。
  改这个文件推到 main，用户打开 App 即是新版，不用重装。
- `Sources/` — 极简 WKWebView 壳 + nativeFetch 桥（绕开接口无 CORS 的问题）。
- GitHub Actions 在 macOS runner 上构建无签名 IPA，用户用全能签等工具自签安装。

## 构建

推到 main 后 Actions 自动构建，Release 里下载 `Reverie.ipa`，
用全能签签名安装。本地预览：`python3 -m http.server -d docs`。

## 许可证

MIT。音乐版权归各平台与版权方所有，本项目仅供个人学习使用。
