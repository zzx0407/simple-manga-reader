import SwiftUI
import UIKit

/// 基于 UIScrollView 分页滚动的漫画翻页视图。
/// 页序按日式漫画从右到左排列：第 0 页在最右，越往后越靠左；
/// 滑动与回弹由原生滚动视图处理，帧率更高、跟手更稳。
struct MangaPagingView: UIViewRepresentable {
    let pageCount: Int
    let size: CGSize
    let images: [Int: UIImage]
    @Binding var index: Int
    let onRequestAround: (Int) -> Void
    let onReachEnd: (() -> Void)?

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
        private var didTriggerEnd = false

        init(_ parent: MangaPagingView) {
            self.parent = parent
        }

        func update(scrollView: UIScrollView, parent: MangaPagingView) {
            self.parent = parent
            self.scrollView = scrollView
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
                for (page, view) in pageViews {
                    view.frame = frame(for: page, size: size)
                }
            }

            syncImages(scrollView: scrollView)

            if layoutChanged {
                let target = offsetX(for: parent.index, size: size)
                scrollView.setContentOffset(CGPoint(x: target, y: 0), animated: false)
                syncedIndex = parent.index
                return
            }

            // SwiftUI 侧改了页码（拖动底部进度条等）：直接跳到目标页
            if syncedIndex != parent.index {
                syncedIndex = parent.index
                let target = offsetX(for: parent.index, size: size)
                scrollView.setContentOffset(CGPoint(x: target, y: 0), animated: false)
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

        // MARK: - UIScrollViewDelegate

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            pulledPastEnd = false
            didTriggerEnd = false
            parent.onRequestAround(parent.index)
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard parent.onReachEnd != nil, !didTriggerEnd else { return }
            guard parent.index == parent.pageCount - 1 else { return }
            let threshold = min(64, max(44, lastSize.width * 0.12))
            if scrollView.contentOffset.x < -threshold {
                pulledPastEnd = true
            }
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            if pulledPastEnd, parent.onReachEnd != nil {
                pulledPastEnd = false
                didTriggerEnd = true
                parent.onReachEnd?()
                return
            }
            if !decelerate {
                finishUserScroll(scrollView)
            }
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            if didTriggerEnd { return }
            finishUserScroll(scrollView)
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
