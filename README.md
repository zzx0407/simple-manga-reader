# 简易阅读 SimpleMangaReader

一个轻量、纯本地的 iOS 漫画 / 小说阅读器，使用 SwiftUI 编写，支持 iOS 17.0 及以上。

由原「简易漫画」升级而来：保留本地漫画阅读的全部功能，并加入本地 TXT / EPUB 小说阅读器。选择一个本地文件夹，书库会**原样保留目录结构**，不需要导入书库，也不依赖网络。

> 当前正式版：**v3.2.0 (320)** · [下载最新版 IPA](https://github.com/zzx0407/simple-manga-reader/releases/latest)

## 功能

### 书库与格式

- 漫画支持读取 **文件夹、ZIP / CBZ、PDF、EPUB、图片文件夹**。
- 小说支持本地 **TXT、EPUB**：TXT 自动识别 UTF-8 / UTF-16 / GB18030 / Big5 等编码；EPUB 解析目录与插图。
- 保留原始目录层级，使用系统自然排序，`01、02、10` 不会乱序。
- 支持搜索，以及「全部 / 未读 / 在读 / 已读」筛选。
- 可显示列表封面缩略图和阅读进度，支持批量选择标记。
- 使用 security-scoped bookmark 记住上次选择的文件夹。
- **自动续读**：默认打开漫画 / 小说直接回到上次阅读位置；可在漫画或小说设置中关闭「打开时自动续读上次进度」，关闭后从头开始阅读。

### 漫画阅读

- **日漫从右到左翻页**；阅读界面默认隐藏，点屏幕中间显示/隐藏，界面显示时点任意位置先收起；界面隐藏时点击左/右区域可分别设置为上一页、下一页或无操作（与小说阅读交互一致）。
- **纵向连续滚动模式**：使用 UIKit 滚动容器，页面高度稳定，快速滚动不跳动、不闪烁；底部提供跳页进度条，拖动时预览页码，松手后跳转。
- **进度条实时跳页（翻页模式）**：拖动时优先显示缩略图 / 低清图，松手后补高清；后台缩略图缓存减少快滑时的黑屏等待。
- **横屏双页拼页**：日漫跨页按从右到左排列。
- **缩放**：双击缩放和两指捏合缩放可分别开关。
- **音量键翻页**：上音量键 = 上一页，下音量键 = 下一页（默认关闭，可在设置中开启）。
- **书签与卷间衔接**：支持添加书签、书签列表；读完一卷可无缝进入下一卷，回到上一卷会恢复上次阅读位置。
- **默认自动续读**：重新打开漫画直接回到上次看到的页面；需要从封面重读时，长按漫画文件选择「从头开始阅读」。

### 小说阅读

- **TXT / EPUB 本地阅读**：支持滚动阅读与翻页阅读，翻页使用平滑动画。
- **EPUB 原书排版**：保留原书样式与插图，点击插图可放大查看；也可切换为自定义排版。
- **自定义排版**：字号、行距、段距、页边距、字体、对齐方式、首行缩进、主题与简繁转换。
- **目录、书签、全文搜索、划线笔记**：按章节跳转、记录阅读进度，支持划线摘录与笔记管理。
- **TXT 章节识别与净化**：内置「第 X 章 / 节 / 回 / 卷 / 序章 / 楔子 / 番外」等分章规则，支持自定义分章正则，以及纯文本 / 正则替换净化。
- **听书（TTS）**：使用系统中文语音，自动选择已安装的最高音质语音（高级 > 增强 > 基础），支持手动选择、试听、语速调节、定时关闭和听完一章自动连读下一章；支持退到后台或锁屏继续播放，离开小说阅读时自动停止。

### 夜间阅读与快捷指令

- **夜间阅读（暖色滤镜）**：漫画设置和小说设置里都有「夜间阅读」开关，两者共用同一套配置。
- **乘法暖色滤镜**：按色温给画面乘一层暖色并额外压低亮度，黑色仍是黑色、白色变暖，不像铺黄色蒙版那样把漫画暗部抬灰。
- **三档预设 + 自定义**：暖白、烛光、琥珀三档预设，也可以拖动「色温」「亮度」两个滑块自定义，拖动后自动切到自定义档。
- **小说纸色背景**：自定义排版直接按滤镜换算出纸面与文字颜色；EPUB 原书排版则对整个网页内容套用同一滤镜。
- **快捷指令**：在系统「快捷指令」App 里搜索「简易阅读」，可使用「切换夜间阅读」「开启夜间阅读」「关闭夜间阅读」三个动作，也可用于自动化。
- **控制中心**：iOS 18 及以上可把「夜间阅读」按钮添加到控制中心，点一下打开 App 并切换。
- 系统级的夜览、降低白点值作用在整块屏幕上，App 无法直接调用；设置页里给出了手动开启路径，快捷指令里也可以使用系统自带的「设置夜览」「设置降低白点值」动作。

### 画质与性能

- **自动裁剪白边和黑边**：逐边识别并裁掉四周纯白 / 纯黑等纯色空白边，单侧白边、单侧黑边或不同边颜色不同（例如左白右黑）都能处理，保留少量安全边距。
- **高质量抗锯齿缩放**：缩小扫描页时使用 Lanczos 重采样，减轻网点摩尔纹。
- **预加载页数**：可在设置中选择 2 / 3 / 4 / 5 页，同时作用于翻页模式和纵向滚动模式。
- **阅读进度延迟落盘**：翻页进度先在内存合并，最多每 0.8 秒写入一次，退到后台时立即保存。
- **封面缩略图内存上限**：内存最多保留 240 张，超出后按加载顺序释放，磁盘缩略图缓存仍保留；图片文件夹封面直接按路径缩略解码。
- **目录后台加载**：漫画和小说书库的目录枚举、子文件夹探测都放到后台线程，避免大目录或网盘卡住界面。

### 界面与系统特性

- **Liquid Glass（iOS 26）**：阅读器悬浮栏、按钮使用原生 Liquid Glass 效果，并自动跟随系统「透明 / 色调」设置；漫画与小说设置中均提供液态玻璃总开关，关闭后回退为普通半透明外观。
- iOS 17–25 自动回退为毛玻璃 / 深色半透明效果。
- 支持深色模式与横竖屏。

### 设置与数据

- 漫画设置：夜间阅读（开关、预设、色温、亮度）、打开时自动续读、自动裁边、抗锯齿、保持屏幕常亮、双击缩放、两指缩放、书签开关、点击区域、音量键翻页、预加载页数、双页拼页等。
- 小说设置：夜间阅读（与漫画共用）、打开时自动续读、翻页方式、EPUB 排版、自定义排版、TXT 分章与替换净化、听书语音与语速、液态玻璃开关。
- 列表设置：封面缩略图、阅读进度显示。
- 数据备份：导出 / 恢复阅读记录，包含漫画的阅读进度、已读标记和书签，以及小说的阅读进度、书签和划线笔记；恢复时漫画记录覆盖，小说记录合并（进度保留较新的一条，书签和笔记按 id 去重）。
- 记住上次选择的文件夹；阅读设置自动保存。

## 安装

本仓库的 Release 提供**未签名 IPA**，需要自行签名后安装：

1. 打开 [Releases](https://github.com/zzx0407/simple-manga-reader/releases/latest)，下载 `SimpleMangaReader-unsigned.ipa`。
2. 使用 AltStore、SideStore、Sideloadly 等工具，使用自己的 Apple ID 签名安装。
3. 首次打开后，点击右上角文件夹按钮，选择存放漫画或小说的文件夹即可。

> 系统要求：iOS 17.0 及以上。覆盖安装旧版「简易漫画」会保留原有 Bundle ID 与阅读数据。

## 构建

需要 macOS、Xcode 和 XcodeGen：

```bash
brew install xcodegen
xcodegen generate
xcodebuild -project SimpleMangaReader.xcodeproj -scheme SimpleMangaReader \
  -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath build CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO build
```

也可以直接推送到 GitHub `main` 分支，GitHub Actions 会自动构建未签名 IPA 并发布到 Releases。

## 目录结构

```
SimpleMangaReader/
├── project.yml                       # XcodeGen 工程定义
├── SimpleMangaReader/                # SwiftUI 源码
│   ├── SimpleMangaReaderApp.swift    # App 入口
│   ├── ContentView.swift             # 首页、漫画 / 小说切换
│   ├── FolderStore.swift             # 文件夹书签与权限
│   ├── FolderView.swift              # 漫画书库列表、搜索、筛选
│   ├── VolumeReaderView.swift        # 漫画卷间衔接与格式分发
│   ├── PagedReader.swift             # 漫画翻页模式、进度条跳页、预加载
│   ├── VerticalReaderView.swift      # 漫画纵向连续滚动模式
│   ├── MangaPagingView.swift         # 翻页 UIScrollView 容器
│   ├── ZipReaderView.swift / ZipReaderModel.swift
│   ├── PDFReaderView.swift
│   ├── EpubReaderView.swift / EpubReaderModel.swift / EpubParser.swift
│   ├── ImageFolderReaderView.swift / ImageFolderReaderModel.swift
│   ├── NovelLibraryStore.swift / NovelFolderView.swift
│   ├── NovelReaderView.swift / NovelReaderModel.swift / NovelReaderScript.swift
│   ├── NovelWebView.swift / NovelHTMLBuilder.swift
│   ├── TXTNovelLoader.swift / EPUBNovelLoader.swift
│   ├── NovelTTSController.swift      # 系统中文语音听书
│   ├── NovelSettingsStore.swift / NovelSettingsView.swift
│   ├── NovelModels.swift / NovelTextUtilities.swift
│   ├── PageRenderer.swift            # 图片解码、缩放与 PDF 页面渲染
│   ├── AutoCrop.swift                # 自动裁剪空白页边
│   ├── ReaderSettings.swift / SettingsView.swift
│   ├── ReadingHistory.swift / BookmarkStore.swift / CoverStore.swift
│   ├── VolumeKeyController.swift     # 音量键翻页
│   ├── LiquidGlass.swift             # Liquid Glass 封装与开关
│   ├── NightReading.swift            # 夜间阅读：暖色乘法滤镜与共享状态
│   ├── NightReadingSettingsSection.swift  # 漫画 / 小说设置共用的夜间阅读区块
│   ├── NightReadingIntents.swift     # 快捷指令动作（App Intents / App Shortcuts）
│   ├── NightReadingControlIntent.swift    # 控制中心按钮意图
│   └── ZoomOverlayView.swift         # 缩放浮层
├── SimpleMangaReaderControl/         # 控制中心「夜间阅读」控件（Widget Extension）
├── tools/make_icon.py                # 生成 1024×1024 App 图标
└── .github/workflows/build.yml       # GitHub Actions 自动构建
```

## 依赖

- [ZIPFoundation](https://github.com/weichsel/ZIPFoundation)（MIT）：ZIP 解压。
- iOS 17.0+，SwiftUI / UIKit / PDFKit / AVFoundation。