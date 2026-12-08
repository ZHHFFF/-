# Miuix 界面修正验收

以阶段二字幕提交 `90ab4f0911cd78eccfa2e4c073115b79c734be80` 为界面改版前基线。正式版仍是 Flutter 安卓应用，视觉采用 Miuix 的中性层次、圆角分组和贴边底栏，继续使用拾音自己的名称、图标和梅色强调。

发现、搜索、我的和节目详情使用 Miuix 脚手架、应用栏、分组卡片和行组件。播放器保留独立的浮动迷你条和原有播放状态，全屏使用 Miuix 圆角卡片、滑块、倍速菜单与逐字稿操作。输入框通过 Flutter 的兼容层保持中文输入和焦点行为，滑块提供读屏的时间读数和步进。相关代码及许可参考见[界面来源与许可](THIRD_PARTY_NOTICES.md)。

## 测试和截图

| 命令 | 退出码 | 实际结果 |
| --- | --- | --- |
| `flutter pub get` | 0 | 锁定 `flutter_miuix 1.4.0` |
| `flutter analyze --no-pub` | 0 | 无问题 |
| `flutter test --no-pub` | 0 | 20 个用例通过。通过 Miuix 导航进入搜索与 RSS 导入、点按与拖动进度条实际 seek、切倍速、Android 返回、迷你播放器、字幕高亮和来源覆盖 |
| `flutter test --no-pub tool/capture_ui_test.dart` | 0 | 改版前和最终版各两个用例，生成 16 张 412 × 915 的 PNG |

图片由 Flutter 渲染引擎在 Linux 测试环境生成，使用合成节目、字幕和播放状态，并模拟 Android 状态栏及底部手势区。前后使用相同的输入、字体、图标和视口。从阶段二提交导出应用源码，复用当前截图夹具渲染改版前版本。

| 场景 | 改版前明 / 暗 | Miuix 明 / 暗 |
| --- | --- | --- |
| 发现 | [浅色](build/ui-evidence/before/light-discover.png) / [深色](build/ui-evidence/before/dark-discover.png) | [浅色](build/ui-evidence/after/light-discover.png) / [深色](build/ui-evidence/after/dark-discover.png) |
| 节目详情 | [浅色](build/ui-evidence/before/light-show.png) / [深色](build/ui-evidence/before/dark-show.png) | [浅色](build/ui-evidence/after/light-show.png) / [深色](build/ui-evidence/after/dark-show.png) |
| 全屏播放 | [浅色](build/ui-evidence/before/light-player.png) / [深色](build/ui-evidence/before/dark-player.png) | [浅色](build/ui-evidence/after/light-player.png) / [深色](build/ui-evidence/after/dark-player.png) |
| 逐字稿 | [浅色](build/ui-evidence/before/light-transcript.png) / [深色](build/ui-evidence/before/dark-transcript.png) | [浅色](build/ui-evidence/after/light-transcript.png) / [深色](build/ui-evidence/after/dark-transcript.png) |

在已按阶段一说明设置 Flutter 环境的仓库根目录运行：

```sh
SHIYIN_UI_CAPTURE_ICON_FONT="$PWD/.tools/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf" \
  SHIYIN_UI_CAPTURE_DIR="$PWD/build/ui-evidence/after" \
  flutter test --no-pub tool/capture_ui_test.dart
```

`SHIYIN_UI_CAPTURE_FONT` 可指定渲染证据使用的本地 CJK 字体，默认使用环境里的 Noto Sans CJK。真实发布者样例及两区搜索结果另见[阶段二验收](VERIFICATION_STAGE2.md)。

## Android 产物

`flutter build apk --debug --no-pub` 退出 0，最终构建用时 27.5 秒。产物为 `build/app/outputs/flutter-apk/app-debug.apk`，包名 `app.shiyin.podcast`，版本 `1.1.1+3`，共 206,641,685 字节，SHA-256 为 `1db0a447a8527f1c28e28600b0e2120345967967b3aee14222d1ef1a20773a34`。

Android SDK 36.0.0 的 `apksigner verify` 退出 0。另用 `aapt dump badging` 和 `aapt dump xmltree <APK> AndroidManifest.xml` 验证三种 ABI、媒体播放前台服务和媒体按钮接收器仍在最终包中。`adb devices -l` 仍为空。装机、系统文件选取交互、耳听字幕同步、后台通知与锁屏按钮仍待 Android 真机验收。
