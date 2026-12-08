# 验收记录

2026-12-07 UTC。目录 `podcast-web-prototype`，独立分支 `main`。运行环境为 Linux、Node.js 24.22.3、npm 11.19.1、Google Chrome for Testing 131.0.6778.85。网页以 412 × 839 CSS 像素的 Pixel 7 竖屏模拟规格测试。

## 公开源

- 节目全名 **Podnews Daily - podcast industry and podcasting news**，单集 **New Zealand Podcast Awards announce winners**。 [RSS](https://podnews.net/rss)
- RSS enclosure 返回 HTTPS 重定向，最终 MP3 的 Range 请求返回 HTTP 206，`Content-Range: bytes 0-131071/4476712`、`Content-Type: audio/mpeg`。FFmpeg 解码片段前两秒退出 0。 [RSS enclosure](https://op3.dev/e,pg=9b024349-ccf0-5f69-a609-6b82873eab3c/podnews.net/audio/podnews261207.mp3) [最终 MP3](https://podnews.net/audio/podnews261207.mp3)
- RSS 同一单集声明发布者 WebVTT。带原型 Origin 的请求返回 HTTP 200，`Content-Type: text/vtt`、`Access-Control-Allow-Origin: *`、6,963 字节，首条开始于 0.480 秒。 [VTT](https://podnews.net/audio/podnews261207.mp3.vtt)
- Apple 公开搜索的 HTTP 探针返回 200 和 `Access-Control-Allow-Origin: *`。Acquired 的 RSS 返回 200、`Access-Control-Allow-Origin: *`。其 LEGO 单集的 Transistor VTT 返回 200，但该响应没提供允许跨域读取的响应头。网页保留错误状态和本地字幕回退。 [Apple 搜索探针](https://itunes.apple.com/search?term=acquired&media=podcast&entity=podcast&country=US&limit=5) [Acquired RSS](https://feeds.transistor.fm/acquired)
- Syntax 原始地址会跳转。采用同一节目的直接 RSS 源，响应 200 和 `Access-Control-Allow-Origin: *`。 [Syntax RSS](https://feeds.megaphone.fm/FSI1483080183)

流量探针可复跑。临时样本放在忽略目录。`dist/` 只包含五个静态运行文件，测试夹具是合成内容。

```sh
mkdir -p .scratch
origin='Origin: http://127.0.0.1:4173'
curl -fLsS --retry 1 --max-time 20 -H "$origin" -D .scratch/rss.headers \
  https://podnews.net/rss -o .scratch/podnews.xml
curl -fLsS --retry 1 --max-time 20 -H "$origin" --range 0-131071 --max-filesize 250000 \
  -D .scratch/mp3.headers \
  'https://op3.dev/e,pg=9b024349-ccf0-5f69-a609-6b82873eab3c/podnews.net/audio/podnews261207.mp3' \
  -o .scratch/podnews-audio.part
ffmpeg -v error -i .scratch/podnews-audio.part -t 2 -f null -
curl -fLsS --retry 1 --max-time 20 -H "$origin" -D .scratch/vtt.headers \
  https://podnews.net/audio/podnews261207.mp3.vtt -o .scratch/podnews.vtt
```

## 最终结果

| 命令 | 退出状态 | 验证内容 |
| --- | --- | --- |
| `npm run build` | 0 | 生成五个静态文件。每个文件与 `src/` 下原文件逐字节一致。 |
| `npm test` | 0 | 6 个单元用例通过。 |
| `for file in src/*.mjs test/*.mjs tool/*.mjs playwright.config.mjs; do node --check "$file"; done` | 0 | JavaScript 语法检查通过。 |
| 下节的 `LIVE_PODCAST=1 npm run test:browser` | 0 | 3 个浏览器用例通过，用时 26.9 秒。 |

手机竖屏合成用例覆盖分类筛选、深色、公开 RSS 格式、迷你播放器、倍速、字幕高亮、停止跟随、回到当前句、本地 SRT 与 VTT、RSS 字幕恢复和刷新续播。真实 Podnews 用例在浏览器中通过 RSS 导入，确认 HTML5 音频时间连续推进，RSS 200、VTT 200、音频 302 → 206。点发布者字幕跳到 15.86 秒并确认高亮，收藏后关闭和重启 Chromium 进程，同一配置文件恢复该收藏与进度。点迷你播放器后，音频从恢复处继续前进。Apple 搜索用例在实际浏览器得到 Acquired 结果。浏览器和 FFmpeg 均为软件验证，尚无现场听音和锁屏证据。

## 浏览器复跑环境

Playwright 1.65.2。默认的 `npx playwright install chromium` 在该环境从 CDN 下载时返回 HTTP 403，退出 1。备用 Chromium 158 可跑合成用例和 Apple 搜索，在该环境的尝试未能让真实 MP3 时间推进。Google 官方 Chrome for Testing 131 跑通了真实源。系统环境出口的 HTTPS 证书由测试进程以环境 CA 公钥固定的方式信任，浏览器跨域规则保持启用。应用自身的连接由浏览器直接发往公开源。

```sh
curl -fLsS --retry 1 --max-time 90 \
  https://storage.googleapis.com/chrome-for-testing-public/131.0.6778.85/linux64/chrome-headless-shell-linux64.zip \
  -o .scratch/cft131.zip
unzip -q .scratch/cft131.zip -d .scratch
pins=$(for ca in /etc/ssl/certs/mitmproxy-ca-cert.pem /etc/ssl/certs/nebula-mitmproxy.pem; do
  openssl x509 -in "$ca" -pubkey -noout | openssl pkey -pubin -outform DER | openssl dgst -sha256 -binary | openssl base64 -A
  printf ','
done)
CHROMIUM_EXECUTABLE="$PWD/.scratch/chrome-headless-shell-linux64/chrome-headless-shell" \
  PLAYWRIGHT_PROXY_SERVER="$HTTPS_PROXY" PLAYWRIGHT_TRUST_PROXY_CA_SPKI="${pins%,}" \
  LIVE_PODCAST=1 npm run test:browser
```

以上 CA 与出口变量仅供该环境复跑。普通网络可用 README 的标准命令。Android 真机扬声器、息屏、锁屏、媒体通知和网页转应用容器仍待验收。

## Flutter 暂停快照

目录 `podcast-player`，分支 `main`，初始仓库尚无 HEAD。唯一未跟踪项为 `.tools/`，保留在原地。Git 初始化通过，Android CLI 安装操作退出 0，`adb devices -l` 当时为空。切换到网页原型时，自动审查拒绝了排队中的 Flutter 源码写入，所确认的工作树只有工具目录。缓存文件记录 Flutter 3.50.2 stable、Dart 3.14.2，工具目录内存在 Android API 36。独立 Flutter SDK 版本命令的会话结果未核实。Flutter 项目尚需 scaffold、依赖、功能、验证和提交，项目级检查从未通过或运行。

用户恢复 Flutter 后，在项目目录继续，环境变量按工具实际安装位置设置。scaffold 前先检查现有工作树。

```sh
export PATH="$PWD/.tools/flutter/bin:$PATH"
export ANDROID_HOME="$PWD/.tools/android"
export ANDROID_USER_HOME="$PWD/.tools/android-user"
flutter --version
flutter doctor -v
"$ANDROID_HOME/platform-tools/adb" devices -l
flutter create --platforms=android --org app.shiyin --project-name podcast .
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```
