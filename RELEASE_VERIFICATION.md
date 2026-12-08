# Android 访客版验收

拾音播客 1.2.1（构建 5），包名 app.shiyin.podcast。此包面向 ARM64 Android 设备，用于直接安装。Apple 登录评估见 [APPLE_SIGN_IN.md](APPLE_SIGN_IN.md)。

## 从源码构建

需要 Flutter 3.50.2 stable、Dart 3.14.2、JDK 21 和 Android API / Build Tools 36。项目内 SDK 路径的配置方式见 [阶段一验收](VERIFICATION.md)。联网安装依赖时可使用 flutter pub get，本次使用预置的依赖缓存离线恢复。

    flutter pub get --offline
    flutter analyze --no-pub
    flutter test --no-pub --reporter expanded
    env 'ORG_GRADLE_PROJECT_force-version-code-ignoring-abi=true' flutter build apk --release --split-per-abi --target-platform android-arm64 --no-pub

最后一条生成未签名的 ARM64 AOT Release APK。按 ABI 分包也会过滤依赖附带的其他架构原生库。Gradle 属性保持构建号为 pubspec.yaml 的原始构建号。项目不会给 Release 包套用调试签名。面向用户的 APK 要在对齐后使用项目的专用 Release 私钥签名。本次使用仓库忽略目录中的独立 PKCS#12 密钥。密码文件通过工具的文件参数读取，私钥和密码都不进入 Git、APK 或日志。以下命令要求项目维护者先配置指向本项目私有签名文件的 SHIYIN_KEYSTORE 和 SHIYIN_PASSWORD_FILE。

    tools="$ANDROID_HOME/build-tools/36.0.0"
    input="build/app/outputs/flutter-apk/app-arm64-v8a-release.apk"
    aligned="build/app/outputs/flutter-apk/shiyin-aligned-unsigned.apk"
    output="build/app/outputs/flutter-apk/shiyin-podcast-1.2.1-arm64.apk"
    "$tools/zipalign" -P 16 -f 4 "$input" "$aligned"
    "$tools/apksigner" sign --ks "$SHIYIN_KEYSTORE" --ks-type PKCS12 --ks-key-alias shiyin-release --ks-pass "file:$SHIYIN_PASSWORD_FILE" --v4-signing-enabled false --out "$output" "$aligned"
    "$tools/apksigner" verify --verbose --print-certs "$output"
    "$tools/zipalign" -c -P 16 4 "$output"
    "$tools/aapt" dump badging "$output"
    "$tools/aapt" dump xmltree "$output" AndroidManifest.xml
    sha256sum "$output"

签名证书属于可以公开的 APK 元数据。使用相同包名和同一签名、提高构建号，可用后续 Release 包原位升级。保留项目专用密钥及密码的受限备份，丢失时无法直接沿用这一证书签发更新。旧调试 APK 使用不同证书。切换到 Release 前如果必须卸载调试版，卸载会删除本地播放进度、收藏、关注、兴趣及导入的逐字稿。需要保留旧测试数据时，先保留原安装，使用另一台 ARM64 设备测试。

## 已执行

| 项目 | 结果 |
| --- | --- |
| 依赖、分析、完整测试 | 三条 Flutter 命令均退出 0，锁文件无改动，分析零问题，31 项测试通过。Widget 新增了无账号入口的访客库测试 |
| dart run tool/verify_charts.dart | 退出 0。大陆和美国公开榜单各 25 条，榜首分别为声动早咖啡和 The Daily。大陆榜首发布者 RSS 有 1,095 个音频单集 |
| dart run tool/verify_catalog.dart .tools/stage-four/roundtable.part | 退出 0。两地合并 35 条唯一结果。Round Table China 的 Can language majors survive AI? 由发布者公开 MP3 返回 HTTP 206，实读 131,072 字节 |
| ffprobe 和 ffmpeg | 均退出 0。主机将下载片段识别为 48 kHz 双声道 MP3，并解码前两秒至空输出 |
| dart run tool/verify_transcripts.dart | 退出 0。Podnews 的 New Zealand Podcast Awards announce winners 实读发布者 VTT 88 句，15.860 秒定位第 5 句，MP3 URL 成功解析。Round Table China 373 集仍无定时逐字稿声明 |
| ARM64 Release 构建 | 退出 0。Flutter 产出 19.9 MB 的单 ABI AOT APK |
| apksigner verify、zipalign -c 和 aapt | 均退出 0。签名 v2、v3，单一签署者。APK 仅含 arm64-v8a，minSdk 24，targetSdk 36，应用不可调试，关闭 Android 应用备份和明文流量。保留 AudioService、MediaButtonReceiver 及媒体播放前台服务权限 |
| APK 条目核验 | 含 AOT libapp.so 和 Flutter 引擎。未发现签名私钥、密码文件或节目媒体、字幕素材 |

正式包文件为 build/app/outputs/flutter-apk/shiyin-podcast-1.2.1-arm64.apk，大小 19,890,941 字节。

- APK SHA-256 为 4cab2b94544988adf97bb9a225430a672773d4bd222307fb98bf8d9fd7f13c39。
- 签署者为 CN=Shiyin Podcast Release，RSA 3072 位。证书 SHA-256 为 a08194164fc5a94d363b8d9534d142ca137d94f4408b5eb18a59665c2cf485ef。已与调试证书比对，两者不同。

## Android 真机待验

连接 ARM64 真机后可用 adb install 安装上面已签名的 APK。相同签名包的原位升级可用 adb install -r。测试前记录 Android 版本、机型、构建号和电池策略。

1. 不登录，打开「发现」与「搜索」，切换两区，搜索 Round Table China 或从发布者 HTTPS RSS 导入，实际听到单集。
2. 播放 10 分钟，保持锁屏。在系统媒体控件验证暂停、继续和进度。解锁后核对应用内位置。
3. 用 Podnews 的上述单集验证逐句高亮、点句跳转、滚动停止跟随和回到当前句，另用本机 SRT / WebVTT 验证导入及恢复发布者版本。
4. 在「我的」验证关注、收藏、分类兴趣和推荐理由，退出进程并重新打开，确认这些数据及对应单集进度保留。用后续同签名高构建号核对原位升级。

公开网络和 Widget 测试已执行。adb devices -l 退出 0，设备列表为空。环境缺少 Android 模拟器程序和 /dev/kvm。实机装机、真实听音、系统后台／锁屏 10 分钟及 Android 实际进程恢复均待验。

## 源码来源

拟公开范围为当前 main 分支的 Flutter 源码、合成测试、项目图标和验收文档。公开课程助手项目只用于视觉参考，使用独立实现及已声明许可的 Flutter Miuix 组件。详见 [来源与许可](THIRD_PARTY_NOTICES.md)。

发布检查遍历 main 可达提交的文件树、提交身份和全部唯一文件内容，并核对最终暂存区。覆盖常见令牌、私钥、含凭据 URL、机器绝对路径、生成目录、密钥库和下载媒体类型。检查无匹配项。版本历史中的二进制仅有自有启动图标。
