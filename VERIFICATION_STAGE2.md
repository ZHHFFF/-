# 阶段二 · 逐字稿验收

阶段一基线为 `7a354596747c4bff5254ba82633f26fd965598d8`。阶段二调试包为 Android `app.shiyin.podcast`，版本 `1.1.0+2`，独立存档在 `.tools/stage-two/app-debug.apk`。

## 验收结果

| 命令 | 退出码 | 实际结果 |
| --- | --- | --- |
| `flutter pub get` | 0 | 锁定依赖已更新 |
| `flutter analyze --no-pub` | 0 | 无问题 |
| `flutter test --no-pub` | 0 | 20 个测试通过，含阶段一全量 |
| `dart run tool/verify_transcripts.dart` | 0 | 读取发布者 RSS、VTT 和音频跳转。Round Table China 的 373 个音频单集仍没有定时字幕声明 |
| `dart run tool/verify_catalog.dart` | 255 | 中国大陆区和美国区的检索已完成，`round table` 合并 35 条唯一结果。回归命令随后遇到 Round Table China 音频探测超时，重试则遇到该节目 RSS 超时。阶段一记录有完整链路通过证据 |
| `flutter build apk --debug --no-pub` | 0 | 约 44.9 秒。APK 168,108,818 字节 |
| `"$ANDROID_HOME/build-tools/36.0.0/apksigner" verify .tools/stage-two/app-debug.apk` | 0 | 签名有效。SHA-256 `187e2c23f2677048d4468ac7640bba2c697685d45b0b8418aad9aae061f4b55e` |
| `"$ANDROID_HOME/platform-tools/adb" devices -l` | 0 | 无连接设备 |

真实节目 **Podnews Daily**，单集 **New Zealand Podcast Awards announce winners**。RSS 返回 HTTP 200（2,326,875 字节），发布者的 WebVTT 也返回 HTTP 200（6,963 字节）。Dart 解析出 88 条字幕，首条开始于 0.480 秒，第五条开始于 15.860 秒。回归脚本检查两个精确时间点并成功解析公开音频重定向。[RSS](https://podnews.net/rss) · [发布者 VTT](https://podnews.net/audio/podnews261207.mp3.vtt) · [最终 MP3](https://podnews.net/audio/podnews261207.mp3)

音频补充探针通过 RSS enclosure 跟随 HTTPS 跳转，Range 请求返回 HTTP 206，`Content-Range: bytes 0-131071/4476712`。对该 131,072 字节片段执行 `ffmpeg -v error -i .tools/stage-two/podnews-audio.part -t 2 -f null -`，退出 0。

Widget 测试在全屏播放器模拟点句 seek、时间高亮、倍速变化、滚动后暂停跟随、回到当前句、导入 SRT、切换发布者与本地字幕、失败重试和切集后丢弃旧响应。单元测试覆盖原语言、多行、cue ID、CRLF／UTF-8 与 UTF-16 BOM、重叠、间隙和毫秒边界。文件选取走 Android 系统文档选择器，原生读取和 HTTP 响应均限制在 3 MiB，解析最多 10,000 条。已保存的本地覆盖按单集使用应用私有存储。

当前环境没有可用 Android 设备或 AVD。系统文件选择器的设备交互、实际同步听音、后台通知和锁屏操作仍待装机验收。

## 界面基线

这一提交仍保留阶段一的 Material 外壳和默认组件特征。虽然有节目封面和迷你播放器，视觉方向与用户曾提出的 Apple Podcasts 参考有落差。后续用户明确以公开课程助手的 Miuix 方向为参考，视觉修正单独提交。

保存的改版前图片来自 Flutter 渲染引擎，使用合成节目内容与 412 × 915 的 Android 竖屏模拟视口。复跑命令为 `SHIYIN_UI_CAPTURE_DIR="$PWD/.tools/stage-two/evidence-before" flutter test --no-pub tool/capture_ui_test.dart`，明暗两个用例均通过。
