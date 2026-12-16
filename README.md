# SimpleMangaReader

一个非常简单的 iOS 本地漫画阅读器：

- 选择一个本地文件夹（Files App / iCloud Drive / 本机目录均可），书库**原样保留目录树**，一层层点进去。
- 只显示子文件夹、`.zip` 和 `.pdf` 文件。
- 排序使用系统自然排序（`localizedStandardCompare`），`01、02、10` 不会乱。
- 点开 ZIP 后解压到临时目录，逐页阅读（支持滑动翻页、底部上一页/下一页按钮、页码）。
- ZIP 内的常见图片格式（jpg/png/webp/gif/bmp/tiff/heic/avif）和 PDF 都能直接读。
- 自动裁剪空白页边：打开页面时自动识别并裁掉四周的纯色空白边（白边、黑边都支持，彩色页也处理），并保留少量安全边距。
- 缩放时高质量抗锯齿：把扫描页缩小到屏幕尺寸时使用 Lanczos 重采样，减轻网点产生的摩尔纹。
- 上面两个功能默认开启，可以在「阅读设置」里全局关闭。
- 记住上次选择的文件夹（security-scoped bookmark）。

## 目录结构

```
SimpleMangaReader/
├── project.yml                  # XcodeGen 工程定义
├── SimpleMangaReader/           # SwiftUI 源码
│   ├── SimpleMangaReaderApp.swift
│   ├── ContentView.swift
│   ├── FolderStore.swift
│   ├── FolderView.swift
│   ├── ReaderSettings.swift     # 全局阅读设置（裁边 / 平滑）
│   ├── SettingsView.swift
│   ├── ZipReaderModel.swift
│   ├── ZipReaderView.swift
│   ├── PDFReaderView.swift      # PDF 只读支持
│   ├── PagedReader.swift        # 通用翻页视图（ZIP / PDF 共用）
│   ├── PageRenderer.swift       # 解码、Lanczos 缩放、PDF 渲染
│   └── AutoCrop.swift           # 自动裁掉纯色空白边
└── .github/workflows/build.yml  # GitHub Actions：macOS 上构建未签名 IPA
```

## 构建

需要 macOS + Xcode + XcodeGen：

```bash
brew install xcodegen
xcodegen generate
xcodebuild -project SimpleMangaReader.xcodeproj -scheme SimpleMangaReader \
  -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath build CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO build
```

或者直接推送到 GitHub，Actions 会自动构建并把 `SimpleMangaReader-unsigned.ipa` 发到 Releases。

## 安装

未签名 IPA 需要用 AltStore / SideStore 使用自己的 Apple ID 签名安装，或使用 Xcode 自签。首次打开后点右上角文件夹按钮，选择存放漫画的文件夹即可。

## 依赖

- [ZIPFoundation](https://github.com/weichsel/ZIPFoundation)（MIT）用于解压 ZIP。
- iOS 17.0+。