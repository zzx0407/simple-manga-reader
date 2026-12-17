# 简易漫画 SimpleMangaReader

一个轻量、纯本地的 iOS 漫画阅读器，使用 SwiftUI 编写，支持 iOS 17.0 及以上。

选择一个本地文件夹，书库会**原样保留目录结构**，不需要导入书库，也不依赖网络。

> 当前正式版：**v2.0.2 (202)** · [下载最新版 IPA](https://github.com/zzx0407/simple-manga-reader/releases/latest)

## 功能

### 书库与格式

- 支持读取 **文件夹、ZIP / CBZ、PDF、EPUB、图片文件夹**。
- 保留原始目录层级，使用系统自然排序，`01、02、10` 不会乱序。
- 支持搜索，以及「全部 / 未读 / 在读 / 已读」筛选。
- 可显示列表封面缩略图和阅读进度，支持批量选择标记。
- 使用 security-scoped bookmark 记住上次选择的文件夹。

### 阅读体验

- **日漫从右到左翻页**；点击左/右区域可分别设置为上一页、下一页或无操作，点击中间区域显示/隐藏界面。
- **纵向连续滚动模式**：使用 UIKit 滚动容器，页面高度稳定，快速滚动不跳动、不闪烁。
- **进度条实时跳页**：拖动时优先显示缩略图 / 低清图，松手后补高清；后台缩略图缓存减少快滑时的黑屏等待。
- **横屏双页拼页**：日漫跨页按从右到左排列。
- **缩放**：双击缩放和两指捏合缩放可分别开关。
- **音量键翻页**：上音量键 = 上一页，下音量键 = 下一页（默认关闭，可在设置中开启）。
- **书签与卷间衔接**：支持添加书签、书签列表；读完一卷可无缝进入下一卷，回到上一卷会恢复上次阅读位置。
- 支持点击翻页、进度条拖动和页码显示。

### 画质与性能

- **自动裁剪空白页边**：自动识别并裁掉四周纯白 / 纯黑等纯色空白边，保留少量安全边距。
- **高质量抗锯齿缩放**：缩小扫描页时使用 Lanczos 重采样，减轻网点摩尔纹。
- **预加载页数**：可在设置中选择 2 / 3 / 4 / 5 页，同时作用于翻页模式和纵向滚动模式。

### 设置与数据

- 阅读设置：自动裁边、抗锯齿、保持屏幕常亮、双击缩放、两指缩放、书签开关。
- 列表设置：封面缩略图、阅读进度显示。
- 数据备份：导出 / 恢复阅读记录，包含阅读进度、已读标记和书签。
- 记住上次选择的文件夹；阅读设置自动保存。

## 安装

本仓库的 Release 提供**未签名 IPA**，需要自行签名后安装：

1. 打开 [Releases](https://github.com/zzx0407/simple-manga-reader/releases/latest)，下载 `SimpleMangaReader-unsigned.ipa`。
2. 使用 AltStore、SideStore、Sideloadly 等工具，使用自己的 Apple ID 签名安装。
3. 首次打开后，点击右上角文件夹按钮，选择存放漫画的文件夹即可。

> 系统要求：iOS 17.0 及以上。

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
│   ├── ContentView.swift             # 首页与文件夹选择
│   ├── FolderStore.swift             # 文件夹书签与权限
│   ├── FolderView.swift              # 书库列表、搜索、筛选
│   ├── VolumeReaderView.swift        # 卷间衔接与格式分发
│   ├── PagedReader.swift             # 翻页模式、进度条跳页、预加载
│   ├── VerticalReaderView.swift      # 纵向连续滚动模式
│   ├── MangaPagingView.swift         # 翻页 UIScrollView 容器
│   ├── ZipReaderView.swift / ZipReaderModel.swift
│   ├── PDFReaderView.swift
│   ├── EpubReaderView.swift / EpubReaderModel.swift / EpubParser.swift
│   ├── ImageFolderReaderView.swift / ImageFolderReaderModel.swift
│   ├── PageRenderer.swift            # 图片解码、缩放与 PDF 页面渲染
│   ├── AutoCrop.swift                # 自动裁剪空白页边
│   ├── ReaderSettings.swift / SettingsView.swift
│   ├── ReadingHistory.swift / BookmarkStore.swift / CoverStore.swift
│   ├── VolumeKeyController.swift     # 音量键翻页
│   └── ZoomOverlayView.swift         # 缩放浮层
├── tools/make_icon.py                # 生成 1024×1024 App 图标
└── .github/workflows/build.yml       # GitHub Actions 自动构建
```

## 依赖

- [ZIPFoundation](https://github.com/weichsel/ZIPFoundation)（MIT）：ZIP 解压。
- iOS 17.0+，SwiftUI / UIKit / PDFKit。