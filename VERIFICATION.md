# 阶段一验收

## 环境

2026-12-08 UTC。Flutter 3.50.2 stable（`7ba05ddf9b`）、Dart 3.14.2、构建使用 Temurin JDK 21.0.13.1，系统自带的是 OpenJDK 21.0.13 JRE。Android SDK API 35 和 36、Build Tools 35.0.0 和 36.0.0、NDK 28.2.13676358 和 CMake 3.22.1。工具、下载缓存、公开媒体样本和日志在忽略的 `.tools/` 下。

在仓库根目录复现本机环境时使用以下设置。Flutter 源码的 Azure 环境探测会访问实例元数据，初次启动被自动审查拒绝。设置 Flutter 支持的 CI 模式并关闭遥测后，工具可正常启动。

```sh
export JAVA_HOME="$PWD/.tools/jdk21"
export PATH="$JAVA_HOME/bin:$PWD/.tools/flutter/bin:$PATH"
export ANDROID_HOME="$PWD/.tools/android"
export ANDROID_USER_HOME="$PWD/.tools/android-user"
export PUB_CACHE="$PWD/.tools/pub-cache"
export GRADLE_USER_HOME="$PWD/.tools/gradle"
export CI=true FLUTTER_SUPPRESS_ANALYTICS=true
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.directory GIT_CONFIG_VALUE_0="$PWD/.tools/flutter"
```

## 通过的检查

| 命令 | 退出码 | 结果 |
| --- | --- | --- |
| `flutter --version` | 0 | Flutter 和 Dart 版本如上 |
| `flutter pub get` | 0 | 使用锁定依赖，包括官方 material_ui 1.13.0、audio_service 0.18.19、just_audio 0.10.6、audio_session 0.2.4、shared_preferences 2.5.6、xml 6.6.1 |
| `flutter analyze --no-pub` | 0 | 无问题 |
| `flutter test --no-pub` | 0 | 11 个用例，通过两区优先级与去重、部分失败、取消、RSS、界面入口和恢复进度等检查 |
| `flutter build bundle --debug --no-pub --asset-dir .tools/flutter-bundle` | 0 | 生成 Flutter 调试资源与 `kernel_blob.bin` |
| `dart run tool/verify_catalog.dart .tools/smoke/dart-final-audio.part` | 0 | 应用使用的 Dart 数据层直接命中公开节目，导入 RSS 并解析音频跳转 |
| `ffmpeg -v error -i .tools/smoke/dart-final-audio.part -t 2 -f null -` | 0 | 解码真实 MP3 片段前两秒 |
| `"$ANDROID_HOME/platform-tools/adb" devices -l` | 0 | 设备列表为空，环境没有 `/dev/kvm` |
| `flutter emulators` | 1 | 未发现 Android AVD 镜像 |

## 公开内容证据

- China Plus 的 **Round Table China**（Apple ID `793040690`）在 Apple 中国大陆区网页和 `country=CN` 公开搜索同时存在。Dart 用 `round table` 命中，映射到发布者 RSS。两区合并后返回 35 条唯一结果，目标 ID 只出现一次。 [中国大陆区节目页](https://podcasts.apple.com/cn/podcast/round-table-china/id793040690) [发布者 RSS](https://aezfm.meldingcloud.com/rss/program/11)
- 中国大陆区 `故事FM` 命中 **故事FM**（`1256399960`），美国区 `Acquired` 命中 **Acquired**（`1050462261`）。 [故事FM RSS](https://feeds.storyfm.cn/storyfm.xml) [Acquired RSS](https://feeds.transistor.fm/acquired)
- Apple 文档称公开接口限额约每分钟 20 次且可能变化。应用每批最多两次请求，批次间距六秒，成功结果短时缓存。每区请求单独有 15 秒超时。新查询取消旧连接。节目网页与公共 API 目录的完整一致性没有验证。 [Apple 搜索文档](https://performance-partners.apple.com/search-api)
- Round Table China RSS 实测 HTTP 200，共 400 项，其中 373 项是音频，27 项为视频。当次 feed 没有声明时间字幕。实际读取 **Can language majors survive AI?** 的 RSS enclosure，HTTPS 跳转至发布音频端，Range 请求返回 HTTP 206 和 `Content-Range: bytes 0-131071/35527724`。 [RSS enclosure](https://dts.podtrac.com/redirect.mp3/radio-res.cgtn.com/ueditor/audio/2612/1096630979059.mp3) [最终 MP3](https://radio-res.cgtn.com/ueditor/audio/2612/1096630979059.mp3)

## Android 构建和设备验收

最终 `flutter build apk --debug --no-pub` 退出 0，Gradle `assembleDebug` 用时 285.2 秒。产物为 `build/app/outputs/flutter-apk/app-debug.apk`，168,002,574 字节，SHA-256 `3b9265d503281fb11f12df82d6c6f274a97638cd153e6925d6cbb9a39538e6db`。

`"$ANDROID_HOME/build-tools/36.0.0/apksigner" verify build/app/outputs/flutter-apk/app-debug.apk` 退出 0。用同版本 `aapt dump badging` 和 `aapt dump xmltree <APK> AndroidManifest.xml` 核对了包名 `app.shiyin.podcast`、应用名「拾音播客」、min SDK 24、target SDK 36、媒体播放前台服务和媒体按钮接收器。

**构建恢复记录。** `flutter build apk --debug --no-pub` 首次退出 1，Java 获取 Gradle 9.5.0 分发包时网络不可达。使用官方 SHA-256 核验并缓存分发包后，Gradle 成功启动，第二次仍退出 1，Flutter Gradle 插件的 `org.gradle.kotlin.kotlin-dsl:6.5.7` 无法从 Gradle Plugin Portal 解析。将 Gradle 指向当前环境配置的 HTTPS 下载路由后，插件依赖已解析，第三次退出 1，系统 Java 安装没有 `JAVA_COMPILER`，因此继续使用项目内完整 JDK。一次重试因前一命令的临时下载路由已经关闭而退出 1。以当前命令的环境路由刷新本地 Gradle 设置后，APK 构建和上述检查通过。

Dart 数据层、Widget 与 FFmpeg 的结果证明目录、解析、界面控制和软件解码。Android 真机首次启动、扬声器、后台播放、媒体通知和锁屏仍待验收。可用真机连接后运行 `flutter run -d <设备 ID>`，再通过「发现」打开 Round Table China，播放测试单集，验证通知暂停、锁屏前后跳转及重新打开续播。
