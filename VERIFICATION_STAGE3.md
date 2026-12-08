# 第三阶段验收 · 收藏与推荐

本阶段基于已验收的 Miuix 提交 d991bdf3a39f95e41c05d482d06a44fcdd234858。Android 版本为 1.2.0，构建号为 4。

- 「发现」首开即可看到编辑精选。地区榜单默认中国大陆区，可切换到美国区。榜单注明来源、地区、更新时间和缓存状态。上游不可用且没有有效缓存时，可返回编辑精选。另一个地区仍可加载。
- 在节目详情关注节目，在单集列表或全屏播放器收藏单集。「我的」可打开和取消关注或收藏。多个未听完的单集按最近使用顺序显示，从本机进度继续。
- 可按分类浏览和设置兴趣。推荐逐条说明来自兴趣、同类关注或本机有效收听。兴趣权重为 6，每个同类关注加 3（最多 3 个），每个有效收听单集加 2（最多 4 个）。有效收听累计实际推进满 30 秒，缓冲、暂停和拖动跳过的时间不计。可在「我的」停用或清除收听偏好，续播进度独立保存。
- 推荐凭 Apple ID 和已知规范 RSS 去重。同分时依次选编辑精选、中国大陆榜单和美国榜单，保留榜单原始名次。数据保存在本机，无账号、服务器或遥测。

## 公开网络验证

2026 年 12 月 8 日实跑应用的 Dart HTTP、地区查询和解析。Apple iTunes Store 的公开热门播客 feed 可能与 Apple Podcasts 网页榜单有差异。

| 地区 | 本次返回 | 地区查询与 RSS |
| --- | --- | --- |
| [中国大陆](https://itunes.apple.com/cn/rss/toppodcasts/limit=25/json) | 25 条。更新于 07:15:50 UTC。前 3 位为声动早咖啡、凹凸电波、岩中花述 | 首位 Apple ID 1573189055。打开[发布者 RSS](https://www.ximalaya.com/album/51076156.xml)解析出 1,095 个音频单集 |
| [美国](https://itunes.apple.com/us/rss/toppodcasts/limit=25/json) | 25 条。更新于 07:16:14 UTC。前 3 位为 The Daily、Crime Junkie、The Joe Rogan Experience | 首位 Apple ID 1200361736，地区查询返回[发布者 RSS](https://feeds.simplecast.com/Sl5CSM3S) |

每区分别缓存榜单，常规读取的刷新间隔为 4 小时。缓存的请求时间和榜单发布时间均须在 7 天内。空、损坏、错误地区和过期响应进入降级状态。

## 执行记录

Flutter 3.50.2 stable，Dart 3.14.2，Temurin JDK 21.0.13.1，Android SDK / Build Tools 36。项目内工具路径见[阶段一验收](VERIFICATION.md)。

| 命令 | 退出码 | 结果 |
| --- | --- | --- |
| flutter pub get --offline | 0 | 恢复锁定依赖，锁文件无改动 |
| flutter analyze --no-pub | 0 | 零问题 |
| flutter test --no-pub --reporter expanded | 0 | 30 项通过 |
| dart run tool/verify_charts.dart | 0 | 真实双区榜单、首位节目地区查询、中国大陆区发布者 RSS |
| dart run tool/verify_catalog.dart | 0 | 大陆区命中 Round Table China 和故事FM，美国区命中 Acquired。两区合并后有 35 条唯一结果。Round Table China 有 373 个带音频单集，成功解析 MP3 地址 |
| dart run tool/verify_transcripts.dart | 0 | Podnews 实读 88 句，15.860 秒定位第 5 句。Round Table China 的 373 个音频单集均无支持的定时字幕声明 |
| flutter build apk --debug --no-pub | 0 | 生成 build/app/outputs/flutter-apk/app-debug.apk |
| "$ANDROID_HOME/build-tools/36.0.0/apksigner" verify --verbose build/app/outputs/flutter-apk/app-debug.apk | 0 | 签名方案 v2 验证通过 |
| "$ANDROID_HOME/build-tools/36.0.0/aapt" dump badging build/app/outputs/flutter-apk/app-debug.apk | 0 | app.shiyin.podcast，1.2.0／4，包含 arm64-v8a、armeabi-v7a、x86_64 |
| "$ANDROID_HOME/build-tools/36.0.0/aapt" dump xmltree build/app/outputs/flutter-apk/app-debug.apk AndroidManifest.xml | 0 | 含 AudioService、MediaButtonReceiver 和媒体播放前台服务权限 |
| "$ANDROID_HOME/platform-tools/adb" devices -l | 0 | 设备列表为空。环境无 Android 模拟器程序和 /dev/kvm |

APK SHA-256 为 157c8f982e106409d2435cae654ea7cb3a3c4b1ed001580bedd7c3f5d7add836，大小 173,890,561 字节。

Widget 测试经应用页面完成关注与取消、收藏与取消、模拟重开后从 43 秒续播、分类兴趣改变推荐、两区榜单切换及单区失败降级。使用合成目录、模拟音频和内存持久层重建应用。单元测试另覆盖旧进度升级、多单集续播、确定性排序、缓存失效和有效收听阈值。公开网络验证覆盖榜单、RSS、逐字稿和媒体地址。设备装机、真实听音、后台通知、锁屏控制和 Android 进程退出后的实际恢复均待设备复核。
