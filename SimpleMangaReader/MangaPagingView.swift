import SwiftUI
import UIKit

enum ReaderTapZone {
    case left
    case center
    case right

    /// 与小说阅读保持一致：左右各 28% 为翻页区，中间 44% 为控制栏切换区。
    static let edgeRatio: CGFloat = 0.28

    static func zone(viewportX: CGFloat, width: CGFloat) -> ReaderTapZone {
        guard width > 0 else { return .center }
        let ratio = viewportX / width
        if ratio < edgeRatio { return .left }
        if ratio > 1 - edgeRatio { return .right }
        return .center
    }
}

/// 基于 UIScrollView 分页滚动的漫画翻页视图。
/// 页序按日式漫画从右到左排列：第 0 页在最右，越往后越靠左；
/// 在最后一页继续向右滑会触发 onReachEnd，在第一页继续向左滑会触发 onReachStart。
struct MangaPagingView: UIViewRepresentable {
    let pageCount: Int
    let size: CGSize
    let images: [Int: UIImage]
    @Binding var index: Int
    let onRequestAround: (Int) -> Void
    let onReachEnd: (() -> Void)?
    let onReachStart: (() -> Void)?
    let doubleTapZoomEnabled: Bool
    let pinchZoomEnabled: Bool
    let animatePaging: Bool
    let onTapZone: (ReaderTapZone) -> Void
    let onZoomGesture: (CGPoint, CGFloat) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.isPagingEnabled = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceVertical = false
        scrollView.alwaysBounceHorizontal = true
        scrollView.bounces = true
        scrollView.backgroundColor = .black
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.isDirectionalLockEnabled = true
        scrollView.delegate = context.coordinator

        let doubleTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleDoubleTap(_:))
        )
        doubleTap.numberOfTapsRequired = 2
        doubleTap.isEnabled = doubleTapZoomEnabled
        let singleTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleSingleTap(_:))
        )
        singleTap.require(toFail: doubleTap)
        let pinch = UIPinchGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handlePinch(_:))
        )
        pinch.isEnabled = pinchZoomEnabled
        scrollView.addGestureRecognizer(doubleTap)
        scrollView.addGestureRecognizer(singleTap)
        scrollView.addGestureRecognizer(pinch)
        context.coordinator.doubleTapRecognizer = doubleTap
        context.coordinator.pinchRecognizer = pinch

        return scrollView
    }

    func updateUIView(_ scrollView: UIScrollView, context: Context) {
        context.coordinator.update(scrollView: scrollView, parent: self)
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        private var parent: MangaPagingView
        private weak var scrollView: UIScrollView?
        private var pageViews: [Int: UIImageView] = [:]
        private var lastSize: CGSize = .zero
        private var lastPageCount: Int = 0
        private var syncedIndex: Int?
        private var pulledPastEnd = false
        private var pulledPastStart = false
        private var didTriggerEnd = false
        private var didTriggerStart = false
        private var pinchTriggered = false
        private var isAnimatingProgrammaticScroll = false
        weak var doubleTapRecognizer: UITapGestureRecognizer?
        weak var pinchRecognizer: UIPinchGestureRecognizer?

        init(_ parent: MangaPagingView) {
            self.parent = parent
        }

        func update(scrollView: UIScrollView, parent: MangaPagingView) {
            self.parent = parent
            self.scrollView = scrollView
            doubleTapRecognizer?.isEnabled = parent.doubleTapZoomEnabled
            pinchRecognizer?.isEnabled = parent.pinchZoomEnabled
            let size = parent.size
            guard size.width > 0, size.height > 0, parent.pageCount > 0 else { return }

            let layoutChanged = abs(size.width - lastSize.width) > 0.5
                || abs(size.height - lastSize.height) > 0.5
                || parent.pageCount != lastPageCount

            if layoutChanged {
                lastSize = size
                lastPageCount = parent.pageCount
                scrollView.frame = CGRect(origin: .zero, size: size)
                scrollView.contentSize = CGSize(
                    width: CGFloat(parent.pageCount) * size.width,
                    height: size.height
                )
                for page in Array(pageViews.keys) {
                    guard let view = pageViews[page] else { continue }
                    if page >= parent.pageCount {
                        view.removeFromSuperview()
                        pageViews.removeValue(forKey: page)
                    } else {
                        view.frame = frame(for: page, size: size)
                    }
                }
            }

            syncImages(scrollView: scrollView)

            if layoutChanged {
                isAnimatingProgrammaticScroll = false
                let target = offsetX(for: parent.index, size: size)
                scrollView.setContentOffset(CGPoint(x: target, y: 0), animated: false)
                syncedIndex = parent.index
                // UIKit 首次布局时可能把 contentOffset 夹回上一页，布局完成后再校正一次
                DispatchQueue.main.async { [weak scrollView] in
                    guard let scrollView else { return }
                    guard !scrollView.isTracking, !scrollView.isDragging, !scrollView.isDecelerating else { return }
                    scrollView.setContentOffset(CGPoint(x: target, y: 0), animated: false)
                }
                return
            }

            // SwiftUI 侧改了页码（拖动底部进度条、音量键、点击翻页等）：跳到目标页；
            // 相邻页且不是进度条拖动时使用平滑滚动动画
            if syncedIndex != parent.index {
                let oldIndex = syncedIndex ?? parent.index
                syncedIndex = parent.index
                let target = offsetX(for: parent.index, size: size)
                let isAdjacent = abs(parent.index - oldIndex) == 1
                let shouldAnimate = parent.animatePaging && isAdjacent
                    && abs(scrollView.contentOffset.x - target) > 1
                if shouldAnimate {
                    isAnimatingProgrammaticScroll = true
                    scrollView.setContentOffset(CGPoint(x: target, y: 0), animated: true)
                } else {
                    isAnimatingProgrammaticScroll = false
                    scrollView.setContentOffset(CGPoint(x: target, y: 0), animated: false)
                }
            } else if !isAnimatingProgrammaticScroll,
                      !scrollView.isTracking, !scrollView.isDragging, !scrollView.isDecelerating {
                // 防止首次打开时偏移量被系统少算一页：静置状态下发现偏移与当前页不符就校正
                let expected = offsetX(for: parent.index, size: size)
                if abs(scrollView.contentOffset.x - expected) > max(1, size.width * 0.25) {
                    scrollView.setContentOffset(CGPoint(x: expected, y: 0), animated: false)
                }
            }
        }

        // MARK: - 页面视图管理

        private func frame(for page: Int, size: CGSize) -> CGRect {
            let position = CGFloat(parent.pageCount - 1 - page)
            return CGRect(x: position * size.width, y: 0, width: size.width, height: size.height)
        }

        private func offsetX(for page: Int, size: CGSize) -> CGFloat {
            let clamped = min(max(page, 0), max(parent.pageCount - 1, 0))
            let position = parent.pageCount - 1 - clamped
            return CGFloat(position) * size.width
        }

        private func ensurePageView(_ page: Int, scrollView: UIScrollView, size: CGSize) -> UIImageView {
            if let existing = pageViews[page] {
                return existing
            }
            let view = UIImageView()
            view.backgroundColor = .black
            view.contentMode = .scaleAspectFit
            view.clipsToBounds = true
            view.frame = frame(for: page, size: size)
            scrollView.addSubview(view)
            pageViews[page] = view
            return view
        }

        private func syncImages(scrollView: UIScrollView) {
            let size = lastSize
            guard size.width > 0, size.height > 0 else { return }
            let current = parent.index

            for page in parent.images.keys {
                guard let image = parent.images[page] else { continue }
                let view = ensurePageView(page, scrollView: scrollView, size: size)
                if view.image !== image {
                    view.image = image
                }
            }

            for (page, view) in pageViews {
                if parent.images[page] == nil {
                    view.image = nil
                }
            }

            let stalePages = pageViews.keys.filter { abs($0 - current) > 3 }
            for page in stalePages {
                pageViews.removeValue(forKey: page)?.removeFromSuperview()
            }
        }

        // MARK: - 手势

        @objc func handleSingleTap(_ gesture: UITapGestureRecognizer) {
            guard let scrollView = gesture.view as? UIScrollView else { return }
            let width = max(lastSize.width, scrollView.bounds.width)
            guard width > 0 else { return }
            // UIScrollView 的 location(in:) 是内容坐标系，包含 contentOffset，
            // 直接拿来判断会把后面的页都算成右侧区域；减去 contentOffset 才是当前视口内的 x。
            let viewportX = gesture.location(in: scrollView).x - scrollView.contentOffset.x
            parent.onTapZone(ReaderTapZone.zone(viewportX: viewportX, width: width))
        }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            guard parent.doubleTapZoomEnabled, let pageView = pageViews[parent.index] else { return }
            let point = gesture.location(in: pageView)
            parent.onZoomGesture(point, 2.5)
        }

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            guard parent.pinchZoomEnabled else { return }
            if gesture.state == .began {
                pinchTriggered = false
            }
            guard !pinchTriggered else { return }
            if gesture.scale > 1.15, let pageView = pageViews[parent.index] {
                pinchTriggered = true
                let point = gesture.location(in: pageView)
                let scale = min(max(CGFloat(gesture.scale), 1.8), 3.0)
                parent.onZoomGesture(point, scale)
            }
        }

        // MARK: - UIScrollViewDelegate

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            isAnimatingProgrammaticScroll = false
            pulledPastEnd = false
            pulledPastStart = false
            didTriggerEnd = false
            didTriggerStart = false
            parent.onRequestAround(parent.index)
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            let threshold = min(64, max(44, lastSize.width * 0.12))
            if parent.onReachEnd != nil, !didTriggerEnd,
               parent.index == parent.pageCount - 1,
               scrollView.contentOffset.x < -threshold {
                pulledPastEnd = true
            }
            if parent.onReachStart != nil, !didTriggerStart,
               parent.index == 0 {
                let maxOffset = max(scrollView.contentSize.width - scrollView.bounds.width, 0)
                if scrollView.contentOffset.x > maxOffset + threshold {
                    pulledPastStart = true
                }
            }
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            if pulledPastEnd, parent.onReachEnd != nil {
                pulledPastEnd = false
                didTriggerEnd = true
                parent.onReachEnd?()
                return
            }
            if pulledPastStart, parent.onReachStart != nil {
                pulledPastStart = false
                didTriggerStart = true
                parent.onReachStart?()
                return
            }
            if !decelerate {
                finishUserScroll(scrollView)
            }
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            if didTriggerEnd || didTriggerStart { return }
            finishUserScroll(scrollView)
        }

        func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
            isAnimatingProgrammaticScroll = false
        }

        private func finishUserScroll(_ scrollView: UIScrollView) {
            guard lastSize.width > 0, parent.pageCount > 0 else { return }
            let width = lastSize.width
            let rawPosition = scrollView.contentOffset.x / width
            let position = min(max(Int(rawPosition.rounded()), 0), parent.pageCount - 1)
            let newIndex = parent.pageCount - 1 - position
            let snappedX = CGFloat(position) * width

            if abs(scrollView.contentOffset.x - snappedX) > 0.5 {
                scrollView.setContentOffset(CGPoint(x: snappedX, y: 0), animated: false)
            }

            syncedIndex = newIndex
            if newIndex != parent.index {
                parent.index = newIndex
            }
            parent.onRequestAround(newIndex)
        }
    }
}