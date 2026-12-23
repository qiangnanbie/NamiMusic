# 潮音 · NamiMusic

面向 iPhone、iPad 和 Mac 的中文 SwiftUI 音乐播放器。交互参考 [Coda v0.1.7-my-ui-studio.8](https://github.com/qiangnanbie/Coda-Public/releases/tag/v0.1.7-my-ui-studio.8)。独立工程，使用 AVFoundation 和 MediaPlayer，不依赖 Coda 仓库、第三方 Swift 包或平台账号。

## 在 Mac 上打开

使用 Xcode 16 或更新版本打开 NamiMusic.xcodeproj，选择 NamiMusic scheme 和 My Mac 或 iPhone / iPad 模拟器，按 ⌘R。最低系统为 iOS / iPadOS 17、macOS 14。在 iPhone 或 iPad 真机上运行时，先在 Signing & Capabilities 选择自己的开发团队，按需在 Config/App.xcconfig 修改 PRODUCT_BUNDLE_IDENTIFIER。

在项目根目录运行下列命令可分别构建各端。

~~~sh
bash build.sh simulator
bash build.sh mac
bash build.sh ios
~~~

只运行 bash build.sh 会同时生成 dist/NamiMusic-macOS.zip 和 dist/NamiMusic-iOS-unsigned.ipa。Mac 包为本机临时签名，未经公证。IPA 需要另行签名后安装。仓库根目录附有可手动触发的 GitHub Actions 工作流，不会自动发布版本。

## 试听和导入

- 从推荐页的精选封面开始播放。点迷你播放器进入全屏，向下拖动封面或点左上角收起。迷你播放器支持左右滑动切歌。
- iPhone 竖屏向下浏览时，底栏折叠为当前标签和迷你播放器。向上滚动、回到页面顶部或点标签图标即可展开。iPad 与 Mac 宽屏显示侧栏。窗口够高时，封面和歌词会并排显示。
- 在音乐库选择音频和同名 LRC 文件，可以批量导入。支持范围由系统 AVAudioFile 决定，常用的 MP3、AAC/M4A、WAV、AIFF 和 FLAC 可优先尝试。导入时复制到应用目录，移除只删除副本。若多个音频文件同名，请分批与对应歌词一起选取。
- 可从 HTTPS 音频直链下载有权使用的音乐。下载完成才开始导入，暂不支持流媒体平台网页和受保护的音频。
- 普通 LRC 按行同步，带尖括号时间标记的增强 LRC 可按词高亮。点歌词可跳转。无歌词时可以手动允许 LRCLIB 使用曲名、艺人、专辑和时长进行匹配。联网结果取决于曲库和网络。
- 点心形收藏，更多菜单可创建歌单、添加歌曲和指定下一首。队列支持调整顺序、移除待播歌曲、随机、顺序、列表循环和单曲循环。
- 播放页可调五段均衡器、0.5 至 2 倍速、A–B 循环以及睡眠定时。底栏歌词可在设置中关闭。音量滑块控制应用的输出增益。iOS 可通过系统输出选择器选择 AirPlay 设备。
- Mac 支持空格播放或暂停、⌘← 和 ⌘→ 切歌、⌘O 导入、⌘E 调音。

音乐库、播放历史、歌单和听歌统计在本地保存。自动续播和锁屏控制由系统音频会话与媒体中心管理。本版没有第三方音乐平台登录、跨平台聚合曲库、插件商店和 iCloud 同步。

## 验证

~~~sh
sh Tests/run.sh
python3 Tests/verify.py
python3 Tools/package.py
~~~

第一条运行纯 Swift 行为测试。第二条检查 iOS / Mac 语法、工程文件、图标尺寸、试听资源和歌词时间轴，安装 FFmpeg 时还会验证媒体解码。第三条复查并在工程外生成 NamiMusic-Source.zip。语法检查无法取代 Apple SDK 编译。

建议在真机验证耳机断开、音频中断、锁屏控制、进入后台、切歌、播放到结尾、重新启动和大批量导入。在 Mac 上还应检查沙盒文件选择、窗口缩放及键盘操作。

