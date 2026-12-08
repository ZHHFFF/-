# 拾音播客 · 网页原型

面向 Android 竖屏的简体中文播客网页。圆角面板、系统浅深色、底部导航和封面播放器采用 Miuix 风格，自绘标识与推荐卡片。节目、单集和字幕以发布语言显示。

## 本地预览

需要 Node.js 22 或更高版本。静态应用运行时零 npm 依赖。

```sh
npm ci
npm run build
npm run serve
```

打开 http://127.0.0.1:4173。供发布的文件都在 `dist/`，可直接放到常见 HTTPS 静态站或子目录，入口是 `index.html`。主机应为 `.mjs` 返回 JavaScript MIME 类型。发布后从目标 HTTPS 地址重跑下方的手测，因为跨域策略会因页面来源而变化。

## 手测路线

1. 点「发现」的 **Podnews Daily**，或在「搜索 → 导入 RSS」粘贴 `https://podnews.net/rss`。也可以用英文节目名试搜 **Acquired**。
2. 选有「时间字幕」的单集。确认播放时间前进，收起封面播放器后可用底部迷你播放器暂停和展开。
3. 暂停后点一句字幕，检查播放时间跳转和高亮。手动滚动字幕后点「回到当前句」。用「导入 SRT / VTT」选本地文件，可随时恢复 RSS 字幕。
4. 收藏单集，跳至中间并暂停。刷新后打开「我的」，确认收藏和进度保留。再次点击播放可从记录的位置继续。右上角依次切换跟随系统、浅色和深色。
5. 在目标 Android 浏览器或网页转应用后的容器测试媒体通知、息屏和锁屏按钮。网页使用 Media Session 尝试提供系统媒体信息和操作，具体支持由浏览器、容器和系统决定。

节目搜索使用 Apple 公开 iTunes Search API 的美国区节目目录，仅使用其中的节目名称、作者与公开 RSS 地址。[Apple 接口文档](https://performance-partners.apple.com/search-api)

音频用 HTML5 audio 直接打开发布者 RSS 的 HTTPS enclosure。字幕读取 Podcasting 2.0 的 transcript 地址，支持 WebVTT 和 SRT。手动字幕只在当前页面读取，刷新后重新使用 RSS。收藏、上次单集、最近 200 个单集的进度、倍速和主题按浏览器来源存放在 localStorage。[Podcasting 2.0 字幕规范](https://podcastindex.org/namespace/1.0#transcript)

RSS 和字幕须允许浏览器跨域读取，不同发布者的支持程度不同。读取失败时可尝试其他公开源，或用从发布者取得的本地字幕。发现页是按主题整理的公开节目列表。仓库内容可离线构建，节目播放和 RSS 刷新需要网络。

## 自动验证

```sh
npm test
npx playwright install chromium
npm run test:browser
LIVE_PODCAST=1 npm run test:browser
```

浏览器默认以 Chromium 模拟 Pixel 7 竖屏。第一条浏览器用例用合成 RSS、音频和字幕验证交互。设置 `LIVE_PODCAST=1` 启用真实 RSS、VTT、音频与 Apple 搜索用例。报错可查看 `test-results/`。如已安装 Chromium，可用 `CHROMIUM_EXECUTABLE` 指定其路径。具体结果和 Flutter 暂停快照见 [验收记录](VERIFICATION.md)。
