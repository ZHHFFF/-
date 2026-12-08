# 拾音播客 · Android

Flutter 安卓播客播放器。界面使用简体中文，节目和单集保留发布者的原语言。采用 Flutter Miuix 的分组卡片、固定底栏和浅深色主题，保留拾音自有的图标、梅色强调与封面播放器。

## 使用

- 「发现」首开即可浏览编辑精选，也可按分类浏览推荐或切换中国大陆区／美国区 Apple 榜单。在「搜索」输入节目名可跨区查找。目录同时查询 Apple 中国大陆区和美国区（国际），中国大陆区结果优先。一个目录暂不可用时，界面仍显示另一个目录的结果。
- 在「搜索」粘贴发布者的 HTTPS RSS，也能直接打开节目。可用示例为 `https://aezfm.meldingcloud.com/rss/program/11`。
- 点单集进入封面播放器。可拖动进度、暂停、前后跳转和切换倍速。收起后可继续通过底部迷你播放器控制。
- 在节目详情关注节目，在单集列表或播放器收藏单集。「我的」可管理关注、收藏、继续收听和兴趣。重开应用后可从设备保存的位置继续。系统通知与锁屏控件由 Android 媒体会话提供，设备实测状态见验收记录。

你可以选择分类兴趣，并在「我的」关闭或清除用于推荐的有效收听记录。推荐行会注明使用了兴趣、关注或分类收听信号，数据保存在本机。

搜索使用 Apple 的公开 Search API，地区榜单使用 Apple iTunes Store 公开热门播客 feed。榜单显示地区、更新时间和缓存状态。节目内容和音频直接访问发布者公开的 HTTPS RSS 与 enclosure。应用仅列出可识别的音频单集。公开搜索结果会随地区、关键词及上游变化，也可能与 Apple Podcasts 原生目录不同。[Apple 搜索文档](https://performance-partners.apple.com/search-api)

## Android 访客版

1.2.1（构建 5）提供面向 ARM64 Android 设备的优化安装包。安装后可直接使用全部访客功能。资料保存在本机，本版没有 Apple 登录或 Apple Podcasts 同步。[Apple 登录评估](APPLE_SIGN_IN.md)

如果手机已装阶段测试的调试版，Android 会拒绝用不同签名的正式包覆盖。卸载调试版会清除其中的关注、收藏、进度、兴趣及手动逐字稿。正式包后续升级须沿用其签名，并使用更高构建号。[签名、安装和验收](RELEASE_VERIFICATION.md)

## 本地开发

Flutter 3.50.2 stable、Dart 3.14.2、JDK 21、Android API 36。运行环境如需要项目内工具路径，见[验收记录](VERIFICATION.md)。

```sh
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --debug --no-pub
```

阶段一覆盖搜索、导入、音频播放和续播。阶段二增加逐字稿和本地 SRT／WebVTT 覆盖。打开全屏播放器后，点右上角的字幕按钮可直达逐字稿，点字幕按时间跳转。阶段三增加了关注、收藏、多个单集续播、榜单和本机推荐。

[逐字稿验收](VERIFICATION_STAGE2.md) · [Miuix 界面验收](VERIFICATION_MIUIX.md) · [界面来源与许可](THIRD_PARTY_NOTICES.md) · [收藏与推荐验收](VERIFICATION_STAGE3.md)
