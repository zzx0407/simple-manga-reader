import SwiftUI
import UIKit

struct ZoomRequest: Identifiable {
    let id = UUID()
    let image: UIImage
    /// 双击/捏合位置，坐标相对于整页视图（与全屏视图坐标一致）。
    let focus: CGPoint
    let initialScale: CGFloat
    let doubleTapEnabled: Bool
    let pinchEnabled: Bool

    init(
        image: UIImage,
        focus: CGPoint,
        initialScale: CGFloat,
        doubleTapEnabled: Bool = true,
        pinchEnabled: Bool = true
    ) {
        self.image = image
        self.focus = focus
        self.initialScale = initialScale
        self.doubleTapEnabled = doubleTapEnabled
        self.pinchEnabled = pinchEnabled
    }
}

/// 双击或捏合后弹出的缩放查看层：支持双指缩放、拖动，双击在 1x 与 2.5x 间切换。
struct ZoomOverlayView: View {
    let request: ZoomRequest
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            ZoomableImageView(request: request)
                .ignoresSafeArea()
            VStack {
                HStack {
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .liquidGlass(cornerRadius: 20, variant: .clear, fallbackDark: true)
                    }
                    .padding(.trailing, 16)
                    .padding(.top, 8)
                }
                Spacer()
            }
        }
        .transition(.opacity)
    }
}

private struct ZoomableImageView: UIViewRepresentable {
    let request: ZoomRequest

    func makeCoordinator() -> Coordinator {
        Coordinator(request: request)
    }

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.backgroundColor = .black
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.bouncesZoom = true
        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = 4
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.delegate = context.coordinator

        let imageView = UIImageView(image: request.image)
        imageView.backgroundColor = .black
        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = true
        imageView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(imageView)
        context.coordinator.imageView = imageView

        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            imageView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            imageView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            imageView.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor)
        ])

        scrollView.pinchGestureRecognizer?.isEnabled = request.pinchEnabled

        if request.doubleTapEnabled {
            let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
            doubleTap.numberOfTapsRequired = 2
            scrollView.addGestureRecognizer(doubleTap)
        }

        return scrollView
    }

    func updateUIView(_ scrollView: UIScrollView, context: Context) {
        scrollView.pinchGestureRecognizer?.isEnabled = request.pinchEnabled
        context.coordinator.applyInitialZoomIfNeeded(in: scrollView)
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        let request: ZoomRequest
        weak var imageView: UIImageView?
        private var applied = false

        init(request: ZoomRequest) {
            self.request = request
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            imageView
        }

        func applyInitialZoomIfNeeded(in scrollView: UIScrollView) {
            guard !applied else { return }
            guard scrollView.bounds.width > 10, scrollView.bounds.height > 10 else { return }
            applied = true
            scrollView.layoutIfNeeded()
            let scale = max(1, min(request.initialScale, 4))
            guard scale > 1.01 else { return }
            scrollView.setZoomScale(scale, animated: false)
            center(on: request.focus, scale: scale, in: scrollView)
        }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            guard let scrollView = gesture.view as? UIScrollView, let imageView else { return }
            if scrollView.zoomScale > 1.05 {
                scrollView.setZoomScale(1, animated: true)
                return
            }
            let point = gesture.location(in: imageView)
            let targetScale: CGFloat = 2.5
            let width = scrollView.bounds.width / targetScale
            let height = scrollView.bounds.height / targetScale
            let rect = CGRect(
                x: max(0, min(point.x - width / 2, scrollView.bounds.width - width)),
                y: max(0, min(point.y - height / 2, scrollView.bounds.height - height)),
                width: width,
                height: height
            )
            scrollView.zoom(to: rect, animated: true)
        }

        private func center(on point: CGPoint, scale: CGFloat, in scrollView: UIScrollView) {
            let maxX = max(scrollView.contentSize.width - scrollView.bounds.width, 0)
            let maxY = max(scrollView.contentSize.height - scrollView.bounds.height, 0)
            let x = min(max(point.x * scale - scrollView.bounds.width / 2, 0), maxX)
            let y = min(max(point.y * scale - scrollView.bounds.height / 2, 0), maxY)
            scrollView.setContentOffset(CGPoint(x: x, y: y), animated: false)
        }
    }
}