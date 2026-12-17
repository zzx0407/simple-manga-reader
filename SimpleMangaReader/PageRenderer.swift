import UIKit
import CoreImage
import CoreGraphics
import ImageIO

enum PageRenderer {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    /// 把一页渲染成适合屏幕显示的 UIImage。`viewport` 是屏幕像素尺寸。
    static func render(source: PageSource, index: Int, autoCrop: Bool, smoothing: Bool, viewport: CGSize) -> UIImage? {
        switch source {
        case .images(let urls):
            guard index >= 0, index < urls.count else { return nil }
            return loadImage(url: urls[index], autoCrop: autoCrop, smoothing: smoothing, viewport: viewport)
        case .pdf(let handle):
            return renderPDFPage(handle: handle, index: index, autoCrop: autoCrop, smoothing: smoothing, viewport: viewport)
        }
    }

    // MARK: - 图片文件

    private static func loadImage(url: URL, autoCrop: Bool, smoothing: Bool, viewport: CGSize) -> UIImage? {
        let maxSide = max(1, max(viewport.width, viewport.height))
        // 平滑开启时先按 2 倍屏幕尺寸解码，再用 Lanczos 缩到刚好铺满屏幕的尺寸；
        // 关闭时交给 ImageIO 直接缩到屏幕尺寸。
        let decodeLimit = smoothing ? Int(min(maxSide * 2, 6000)) : Int(maxSide)
        guard var cgImage = decodeThumbnail(url: url, maxPixel: decodeLimit) else { return nil }

        if autoCrop, let cropRect = AutoCrop.cropRect(for: cgImage), let cropped = cgImage.cropping(to: cropRect) {
            cgImage = cropped
        }

        if smoothing, let scaled = lanczosScaled(cgImage, maxPixel: fitMaxPixel(for: cgImage, in: viewport)) {
            cgImage = scaled
        }
        return UIImage(cgImage: cgImage)
    }

    private static func decodeThumbnail(url: URL, maxPixel: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    // MARK: - PDF

    private static func renderPDFPage(handle: PDFDocumentHandle, index: Int, autoCrop: Bool, smoothing: Bool, viewport: CGSize) -> UIImage? {
        // CGPDFDocument 的页码从 1 开始
        guard let page = handle.document.page(at: index + 1 + handle.pageOffset) else { return nil }

        var boxType: CGPDFBox = .cropBox
        var box = page.getBoxRect(.cropBox)
        if box.width <= 1 || box.height <= 1 {
            boxType = .mediaBox
            box = page.getBoxRect(.mediaBox)
        }
        guard box.width > 1, box.height > 1 else { return nil }

        let rotation = ((page.rotationAngle % 360) + 360) % 360
        let sideways = rotation == 90 || rotation == 270
        let displaySize = sideways ? CGSize(width: box.height, height: box.width) : box.size
        guard displaySize.width > 0, displaySize.height > 0 else { return nil }

        let viewWidth = max(1, viewport.width)
        let viewHeight = max(1, viewport.height)
        let fitScale = min(viewWidth / displaySize.width, viewHeight / displaySize.height)
        // 矢量页面按屏幕分辨率渲染；平滑开启时先按 2 倍分辨率渲染再 Lanczos 缩小
        let renderScale = max(fitScale * (smoothing ? 2 : 1), 0.01)
        let pixelWidth = max(1, Int((displaySize.width * renderScale).rounded()))
        let pixelHeight = max(1, Int((displaySize.height * renderScale).rounded()))

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        let canvas = CGRect(x: 0, y: 0, width: CGFloat(pixelWidth), height: CGFloat(pixelHeight))
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(canvas)
        context.interpolationQuality = .high

        let transform = page.getDrawingTransform(boxType, rect: canvas, rotate: 0, preserveAspectRatio: true)
        context.concatenate(transform)
        context.drawPDFPage(page)

        guard var cgImage = context.makeImage() else { return nil }

        if autoCrop, let cropRect = AutoCrop.cropRect(for: cgImage), let cropped = cgImage.cropping(to: cropRect) {
            cgImage = cropped
        }
        if smoothing, let scaled = lanczosScaled(cgImage, maxPixel: fitMaxPixel(for: cgImage, in: viewport)) {
            cgImage = scaled
        }
        return UIImage(cgImage: cgImage)
    }

    /// 图片按 scaledToFit 铺进屏幕后，最长边对应的像素数。
    private static func fitMaxPixel(for image: CGImage, in viewport: CGSize) -> CGFloat {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let longest = max(width, height)
        guard longest > 0, viewport.width > 0, viewport.height > 0 else { return longest }
        let scale = min(viewport.width / width, viewport.height / height, 1)
        return longest * scale
    }

    // MARK: - Lanczos 重采样

    private static func lanczosScaled(_ image: CGImage, maxPixel: CGFloat) -> CGImage? {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let longest = max(width, height)
        guard maxPixel > 0, longest > maxPixel else { return image }

        let scale = maxPixel / longest
        let input = CIImage(cgImage: image)
        guard let filter = CIFilter(name: "CILanczosScaleTransform") else { return nil }
        filter.setValue(input, forKey: kCIInputImageKey)
        filter.setValue(scale, forKey: kCIInputScaleKey)
        filter.setValue(1.0, forKey: kCIInputAspectRatioKey)
        guard let output = filter.outputImage else { return nil }
        return ciContext.createCGImage(output, from: output.extent.integral)
    }
}