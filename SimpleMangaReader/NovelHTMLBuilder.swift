import Foundation

@MainActor
enum NovelHTMLBuilder {
    static func effectiveConversion(for book: NovelBook, settings: NovelSettingsStore) -> NovelConversionMode {
        if book.format == .txt {
            return settings.chineseConversion
        }
        return settings.epubLayoutMode == .custom ? settings.chineseConversion : .none
    }

    static func buildHTML(
        chapter: NovelChapter,
        book: NovelBook,
        settings: NovelSettingsStore,
        conversion: NovelConversionMode,
        backgroundHex: String? = nil,
        foregroundHex: String? = nil
    ) -> String {
        let margin = max(8, settings.pageMargin)
        let verticalMargin = max(18, (margin * 0.9).rounded())
        let lineHeight = min(max(settings.lineHeight, 1.2), 2.4)
        let paragraphSpacing = min(max(settings.paragraphSpacing, 0), 30)
        let fontSize = min(max(settings.fontSize, 13), 32)
        let indent = settings.firstLineIndent ? "2em" : "0"
        let align = settings.alignment.cssValue
        let bg = backgroundHex ?? settings.theme.hexBackground
        let fg = foregroundHex ?? settings.theme.hexText
        let fontFamily = settings.fontChoice.cssFamily
        let isPaged = settings.readingMode == .paged
        let modeClass = isPaged ? "nr-paged" : "nr-scroll"
        let darkClass = settings.theme.isDark ? " nr-dark" : ""

        var baseTag = ""
        if book.format == .epub {
            let chapterDir = chapter.originalFileURL?.deletingLastPathComponent() ?? book.readAccessDir
            var baseHref = chapterDir.absoluteString
            if !baseHref.hasSuffix("/") {
                baseHref += "/"
            }
            baseTag = "<base href=\"\(NovelTextUtilities.escapeHTML(baseHref))\">"
        }

        let bodyHTML: String
        switch book.format {
        case .txt:
            let title = NovelTextUtilities.convertChinese(chapter.title, to: conversion)
            let paragraphs = chapter.paragraphs ?? chapter.plainText.components(separatedBy: "\n")
            var parts: [String] = ["<h1 class=\"nr-chapter-title\">\(NovelTextUtilities.escapeHTML(title))</h1>"]
            if paragraphs.isEmpty || paragraphs.allSatisfy({ $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                parts.append("<p class=\"nr-empty\">（本章没有正文）</p>")
            } else {
                for paragraph in paragraphs {
                    let trimmed = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { continue }
                    let converted = NovelTextUtilities.convertChinese(trimmed, to: conversion)
                    parts.append("<p>\(NovelTextUtilities.escapeHTML(converted))</p>")
                }
            }
            bodyHTML = parts.joined(separator: "\n")
        case .epub:
            let raw = chapter.customHTMLBody ?? ""
            let converted = NovelTextUtilities.convertHTMLText(raw, mode: conversion)
            let trimmed = converted.trimmingCharacters(in: .whitespacesAndNewlines)
            bodyHTML = trimmed.isEmpty ? "<p class=\"nr-empty\">（本章没有正文）</p>" : converted
        }

        let css = """
        :root {
          --nr-font-size: \(formatNumber(fontSize))px;
          --nr-line-height: \(formatNumber(lineHeight));
          --nr-para-gap: \(formatNumber(paragraphSpacing))px;
          --nr-page-margin: \(formatNumber(margin))px;
          --nr-v-margin: \(formatNumber(verticalMargin))px;
          --nr-indent: \(indent);
          --nr-align: \(align);
          --nr-bg: \(bg);
          --nr-fg: \(fg);
          --nr-font: \(fontFamily);
        }
        * { box-sizing: border-box; -webkit-tap-highlight-color: transparent; }
        html, body { margin: 0; padding: 0; background: var(--nr-bg); color: var(--nr-fg); }
        body {
          font-family: var(--nr-font);
          font-size: var(--nr-font-size);
          line-height: var(--nr-line-height);
          -webkit-text-size-adjust: 100%;
          overflow-wrap: break-word;
          word-break: break-word;
        }
        #nr-content { padding: var(--nr-v-margin) var(--nr-page-margin); }
        #nr-content, #nr-content * { font-family: inherit !important; color: inherit !important; }
        #nr-content :not(mark):not(.nr-flash) { background-color: transparent !important; }
        #nr-content p {
          margin: 0 0 var(--nr-para-gap) 0 !important;
          padding: 0 !important;
          text-indent: var(--nr-indent) !important;
          text-align: var(--nr-align) !important;
          font-size: inherit !important;
          line-height: inherit !important;
        }
        #nr-content h1, #nr-content h2, #nr-content h3,
        #nr-content h4, #nr-content h5, #nr-content h6 {
          margin: 0.2em 0 0.7em 0 !important;
          padding: 0 !important;
          text-indent: 0 !important;
          text-align: left !important;
          font-weight: 700 !important;
          line-height: 1.35 !important;
          break-after: avoid;
          page-break-after: avoid;
        }
        #nr-content h1 { font-size: 1.45em !important; }
        #nr-content h2 { font-size: 1.3em !important; }
        #nr-content h3 { font-size: 1.18em !important; }
        #nr-content h4, #nr-content h5, #nr-content h6 { font-size: 1.05em !important; }
        #nr-content h1.nr-chapter-title {
          margin-top: 0 !important;
          margin-bottom: calc(var(--nr-para-gap) + 12px) !important;
        }
        #nr-content img, #nr-content svg {
          max-width: 100% !important;
          height: auto !important;
          display: block;
          margin: 10px auto;
          break-inside: avoid;
        }
        #nr-content blockquote {
          margin: 0 0 var(--nr-para-gap) 0 !important;
          padding: 0 0 0 0.9em !important;
          border-left: 3px solid currentColor;
          opacity: 0.82;
        }
        #nr-content hr { border: 0; border-top: 1px solid currentColor; opacity: .25; margin: 16px 0; }
        #nr-content table { max-width: 100%; border-collapse: collapse; margin: 10px auto; }
        #nr-content td, #nr-content th { padding: 4px 6px; }
        #nr-content pre { white-space: pre-wrap !important; }
        #nr-content a { color: inherit !important; text-decoration: underline; }
        #nr-content .nr-empty { opacity: 0.65; text-indent: 0 !important; }
        html.nr-paged, html.nr-paged body { height: 100%; overflow: hidden; }
        html.nr-paged #nr-viewport {
          height: 100vh;
          width: 100vw;
          padding: var(--nr-v-margin) var(--nr-page-margin);
          overflow: hidden;
        }
        html.nr-paged #nr-content {
          padding: 0;
          height: calc(100vh - 2 * var(--nr-v-margin));
          width: 100%;
          column-width: calc(100vw - 2 * var(--nr-page-margin));
          column-gap: calc(2 * var(--nr-page-margin));
          column-fill: auto;
          transform: translate3d(0px, 0px, 0px);
          -webkit-backface-visibility: hidden;
          backface-visibility: hidden;
          will-change: transform;
        }
        html.nr-paged #nr-content img, html.nr-paged #nr-content svg {
          max-height: calc(100vh - 2 * var(--nr-v-margin)) !important;
          width: auto !important;
          object-fit: contain;
        }
        html.nr-paged #nr-content p, html.nr-paged #nr-content li,
        html.nr-paged #nr-content blockquote, html.nr-paged #nr-content figure,
        html.nr-paged #nr-content table { break-inside: avoid-column; }
        #nr-content mark.novel-highlight {
          background-color: rgba(255, 205, 60, 0.48) !important;
          color: inherit !important;
          border-radius: 2px;
        }
        html.nr-dark #nr-content mark.novel-highlight {
          background-color: rgba(255, 205, 60, 0.30) !important;
        }
        #nr-content .nr-flash { animation: nrFlash 1.5s ease-out; border-radius: 2px; }
        @keyframes nrFlash {
          0% { background-color: rgba(255, 205, 60, 0.80); }
          100% { background-color: rgba(255, 205, 60, 0.00); }
        }
        """

        return """
        <!DOCTYPE html>
        <html lang="zh-CN" class="\(modeClass)\(darkClass)">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
        \(baseTag)
        <style>
        \(css)
        </style>
        </head>
        <body>
        <div id="nr-viewport"><div id="nr-content">
        \(bodyHTML)
        </div></div>
        </body>
        </html>
        """
    }

    private static func formatNumber(_ value: Double) -> String {
        if abs(value.rounded() - value) < 0.0001 {
            return String(Int(value.rounded()))
        }
        return String(format: "%.2f", value)
    }
}