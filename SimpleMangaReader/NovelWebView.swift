import SwiftUI
import WebKit
import UIKit
import Foundation

struct NovelWebConfig: Codable, Equatable {
    let mode: String
    let original: Bool
    let fontSize: Double
    let lineHeight: Double
    let paragraphSpacing: Double
    let pageMargin: Double
    let indent: Bool
    let alignment: String
    let fontFamily: String
    let background: String
    let foreground: String
    let isDark: Bool
}

struct NovelViewHighlight: Codable, Equatable {
    let id: String
    let quote: String
    let occurrence: Int
    let startOffset: Int
}

struct NovelJumpTarget: Equatable {
    let id: String
    let anchor: String?
    let quote: String?
    let occurrence: Int
    let startOffset: Int
}

struct NovelWebState: Equatable {
    let page: Int
    let totalPages: Int
    let fraction: Double
    let snippet: String
}

struct NovelSelectionInfo: Equatable {
    let quote: String
    let occurrence: Int
    let startOffset: Int
}

struct NovelWebView: UIViewRepresentable {
    let loadKey: String
    let fileURL: URL
    let readAccessDir: URL
    let config: NovelWebConfig
    let chromeVisible: Bool
    let chapterDirection: Int
    let highlights: [NovelViewHighlight]
    let restoreToken: String
    let restoreFraction: Double
    let jumpTarget: NovelJumpTarget?
    let clearSelectionToken: String
    let onState: (NovelWebState) -> Void
    let onEdge: (Int) -> Void
    let onToggleChrome: () -> Void
    let onImage: (String) -> Void
    let onSelection: (NovelSelectionInfo?) -> Void
    let onReady: () -> Void
    let onLoadError: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let controller = WKUserContentController()
        controller.add(context.coordinator, name: "novel")

        let webConfig = WKWebViewConfiguration()
        webConfig.userContentController = controller
        webConfig.defaultWebpagePreferences.allowsContentJavaScript = true
        webConfig.suppressesIncrementalRendering = false

        let webView = WKWebView(frame: .zero, configuration: webConfig)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = true
        webView.allowsBackForwardNavigationGestures = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.showsVerticalScrollIndicator = false
        webView.scrollView.showsHorizontalScrollIndicator = false
        webView.scrollView.bouncesZoom = false
        context.coordinator.webView = webView
        context.coordinator.applyBackgroundAndScroll(webView, config: config)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.applyBackgroundAndScroll(webView, config: config)
        if context.coordinator.loadedKey != loadKey {
            context.coordinator.load(webView)
        } else if context.coordinator.ready {
            context.coordinator.applyUpdatesIfNeeded(webView)
        }
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "novel")
        uiView.navigationDelegate = nil
        uiView.stopLoading()
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var parent: NovelWebView
        weak var webView: WKWebView?

        private(set) var loadedKey: String?
        private(set) var ready = false
        private var lastConfig: NovelWebConfig?
        private var lastChromeVisible: Bool?
        private var lastHighlights: [NovelViewHighlight]?
        private var lastRestoreToken: String?
        private var lastJumpID: String?
        private var lastClearSelectionToken: String?
        private weak var transitionOverlay: UIImageView?
        private var transitionDirection = 0
        private var snapshotGeneration = 0

        init(_ parent: NovelWebView) {
            self.parent = parent
        }

        func applyBackgroundAndScroll(_ webView: WKWebView, config: NovelWebConfig) {
            let bg: UIColor
            if config.original {
                bg = .white
            } else {
                bg = Self.color(fromHex: config.background) ?? .white
            }
            webView.backgroundColor = bg
            webView.scrollView.backgroundColor = bg
            let isScroll = config.mode == "scroll"
            webView.scrollView.isScrollEnabled = isScroll
            webView.scrollView.bounces = isScroll
            webView.scrollView.alwaysBounceVertical = isScroll
            webView.scrollView.showsVerticalScrollIndicator = false
            webView.scrollView.showsHorizontalScrollIndicator = false
        }

        func load(_ webView: WKWebView) {
            let direction = parent.chapterDirection
            let shouldAnimateTransition = direction != 0 && ready && webView.url != nil
            loadedKey = parent.loadKey
            ready = false
            lastConfig = nil
            lastChromeVisible = nil
            lastHighlights = nil
            lastRestoreToken = nil
            lastJumpID = nil
            lastClearSelectionToken = parent.clearSelectionToken
            snapshotGeneration += 1
            let generation = snapshotGeneration
            removeTransitionOverlay(animated: false)
            let targetURL = parent.fileURL
            let accessDir = parent.readAccessDir

            guard shouldAnimateTransition else {
                webView.loadFileURL(targetURL, allowingReadAccessTo: accessDir)
                return
            }

            webView.takeSnapshot(with: WKSnapshotConfiguration()) { [weak self, weak webView] image, _ in
                DispatchQueue.main.async {
                    guard let self, let webView, self.snapshotGeneration == generation else { return }
                    if let image {
                        let overlay = UIImageView(image: image)
                        overlay.frame = webView.bounds
                        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                        overlay.contentMode = .scaleToFill
                        overlay.isUserInteractionEnabled = false
                        overlay.backgroundColor = .clear
                        webView.addSubview(overlay)
                        self.transitionOverlay = overlay
                        self.transitionDirection = direction
                    }
                    webView.loadFileURL(targetURL, allowingReadAccessTo: accessDir)
                }
            }
        }

        private func removeTransitionOverlay(animated: Bool) {
            guard let overlay = transitionOverlay else { return }
            transitionOverlay = nil
            if animated {
                let direction = transitionDirection
                let isPaged = parent.config.mode == "paged"
                let bounds = overlay.bounds
                var tx: CGFloat = 0
                var ty: CGFloat = 0
                if isPaged {
                    tx = direction > 0 ? -max(bounds.width, 1) : max(bounds.width, 1)
                } else {
                    let dy = min(120, max(60, bounds.height * 0.12))
                    ty = direction > 0 ? -dy : dy
                }
                UIView.animate(
                    withDuration: isPaged ? 0.26 : 0.24,
                    delay: 0,
                    options: [.curveEaseOut, .allowUserInteraction]
                ) {
                    overlay.transform = CGAffineTransform(translationX: tx, y: ty)
                    overlay.alpha = 0
                } completion: { _ in
                    overlay.removeFromSuperview()
                }
            } else {
                overlay.removeFromSuperview()
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let script = NovelReaderScript.source
            webView.evaluateJavaScript(script) { [weak self, weak webView] _, error in
                guard let self, let webView else { return }
                if let error {
                    self.removeTransitionOverlay(animated: false)
                    self.parent.onLoadError("页面初始化失败：\(error.localizedDescription)")
                    return
                }
                self.ready = true
                self.applyInitial(webView)
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handleNavigationError(error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            handleNavigationError(error)
        }

        private func handleNavigationError(_ error: Error) {
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
                return
            }
            DispatchQueue.main.async { [weak self] in
                self?.removeTransitionOverlay(animated: false)
                self?.parent.onLoadError(error.localizedDescription)
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            if navigationAction.navigationType == .linkActivated {
                decisionHandler(.cancel)
                return
            }
            if let url = navigationAction.request.url {
                if url.isFileURL || url.scheme == "about" {
                    decisionHandler(.allow)
                    return
                }
            }
            decisionHandler(.cancel)
        }

        private func applyInitial(_ webView: WKWebView) {
            let config = parent.config
            guard let configJSON = Self.jsonString(config) else { return }
            let highlights = parent.highlights
            let highlightsJSON = Self.jsonString(highlights) ?? "[]"
            let fraction = Self.clampedFraction(parent.restoreFraction)
            let jump = parent.jumpTarget

            lastConfig = config
            lastChromeVisible = parent.chromeVisible
            lastHighlights = highlights
            lastRestoreToken = parent.restoreToken
            lastJumpID = jump?.id
            lastClearSelectionToken = parent.clearSelectionToken
            let chromeJSON = parent.chromeVisible ? "true" : "false"

            eval(webView, "NovelReader.setup(\(configJSON)); NovelReader.setChromeVisible(\(chromeJSON));") { [weak self, weak webView] in
                guard let self, let webView else { return }
                self.eval(webView, "NovelReader.applyHighlights(\(highlightsJSON));") { [weak self, weak webView] in
                    guard let self, let webView else { return }
                    self.eval(webView, "NovelReader.restoreFraction(\(Self.jsNumber(fraction)), false);") { [weak self, weak webView] in
                        guard let self, let webView else { return }
                        if let jump {
                            self.applyJump(webView, jump: jump) { [weak self] in
                                self?.finishInitialLayout()
                            }
                        } else {
                            self.finishInitialLayout()
                        }
                    }
                }
            }
        }

        private func finishInitialLayout() {
            removeTransitionOverlay(animated: true)
            parent.onReady()
        }

        func applyUpdatesIfNeeded(_ webView: WKWebView) {
            if lastConfig != parent.config, let configJSON = Self.jsonString(parent.config) {
                lastConfig = parent.config
                eval(webView, "NovelReader.applyConfig(\(configJSON));")
            }
            if lastChromeVisible != parent.chromeVisible {
                lastChromeVisible = parent.chromeVisible
                let chromeJSON = parent.chromeVisible ? "true" : "false"
                eval(webView, "NovelReader.setChromeVisible(\(chromeJSON));")
            }
            if lastHighlights != parent.highlights {
                lastHighlights = parent.highlights
                let json = Self.jsonString(parent.highlights) ?? "[]"
                eval(webView, "NovelReader.applyHighlights(\(json));")
            }
            if lastRestoreToken != parent.restoreToken {
                lastRestoreToken = parent.restoreToken
                let fraction = Self.clampedFraction(parent.restoreFraction)
                eval(webView, "NovelReader.restoreFraction(\(Self.jsNumber(fraction)), false);")
            }
            if let jump = parent.jumpTarget, lastJumpID != jump.id {
                lastJumpID = jump.id
                applyJump(webView, jump: jump)
            }
            if lastClearSelectionToken != parent.clearSelectionToken {
                lastClearSelectionToken = parent.clearSelectionToken
                eval(webView, "NovelReader.clearSelection();")
            }
        }

        private func applyJump(_ webView: WKWebView, jump: NovelJumpTarget, completion: @escaping () -> Void = {}) {
            if let anchor = jump.anchor, !anchor.isEmpty {
                let json = Self.jsonString(anchor) ?? "\"\""
                eval(webView, "NovelReader.scrollToAnchor(\(json));", completion: completion)
            } else if let quote = jump.quote, !quote.isEmpty {
                let json = Self.jsonString(quote) ?? "\"\""
                let script = "NovelReader.scrollToQuote(\(json), \(max(jump.occurrence, 0)), \(max(jump.startOffset, 0)));"
                eval(webView, script, completion: completion)
            } else {
                completion()
            }
        }

        private func eval(_ webView: WKWebView, _ script: String, completion: @escaping () -> Void = {}) {
            webView.evaluateJavaScript(script) { _, _ in
                DispatchQueue.main.async {
                    completion()
                }
            }
        }

        // MARK: - WKScriptMessageHandler

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "novel",
                  let body = message.body as? [String: Any],
                  let type = body["type"] as? String else { return }

            switch type {
            case "state":
                let page = (body["page"] as? NSNumber)?.intValue ?? 0
                let total = max((body["totalPages"] as? NSNumber)?.intValue ?? 1, 1)
                let fraction = (body["fraction"] as? NSNumber)?.doubleValue ?? 0
                let snippet = body["snippet"] as? String ?? ""
                parent.onState(NovelWebState(
                    page: page,
                    totalPages: total,
                    fraction: Self.clampedFraction(fraction),
                    snippet: snippet
                ))
            case "edge":
                let direction = (body["direction"] as? String) == "prev" ? -1 : 1
                parent.onEdge(direction)
            case "toggleChrome":
                parent.onToggleChrome()
            case "image":
                if let src = body["src"] as? String, !src.isEmpty {
                    parent.onImage(src)
                }
            case "selection":
                let quote = body["quote"] as? String ?? ""
                if quote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    parent.onSelection(nil)
                } else {
                    let occurrence = (body["occurrence"] as? NSNumber)?.intValue ?? 0
                    let startOffset = (body["startOffset"] as? NSNumber)?.intValue ?? 0
                    parent.onSelection(NovelSelectionInfo(
                        quote: quote,
                        occurrence: max(occurrence, 0),
                        startOffset: max(startOffset, 0)
                    ))
                }
            default:
                break
            }
        }

        // MARK: - Helpers

        private static func jsonString<T: Encodable>(_ value: T) -> String? {
            let encoder = JSONEncoder()
            guard let data = try? encoder.encode(value),
                  let string = String(data: data, encoding: .utf8) else { return nil }
            return string
        }

        private static func clampedFraction(_ value: Double) -> Double {
            guard value.isFinite else { return 0 }
            return min(max(value, 0), 1)
        }

        private static func jsNumber(_ value: Double) -> String {
            let clamped = clampedFraction(value)
            return String(clamped)
        }

        private static func color(fromHex hex: String) -> UIColor? {
            var string = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            if string.hasPrefix("#") {
                string.removeFirst()
            }
            guard string.count == 6, let value = UInt64(string, radix: 16) else { return nil }
            let red = CGFloat((value & 0xFF0000) >> 16) / 255.0
            let green = CGFloat((value & 0x00FF00) >> 8) / 255.0
            let blue = CGFloat(value & 0x0000FF) / 255.0
            return UIColor(red: red, green: green, blue: blue, alpha: 1)
        }
    }
}