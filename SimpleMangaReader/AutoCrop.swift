import CoreGraphics

/// 自动识别并裁掉页面四周的纯色空白边（白边、黑边等）。
enum AutoCrop {
    /// 分析用缩略图的最长边
    private static let analysisMaxSide = 640
    /// 与背景色的单通道最大差值（0–255），用于容忍 JPEG 压缩噪点
    private static let colorTolerance = 24
    /// 一行/列里允许出现的非背景像素比例，用于容忍灰尘点
    private static let noiseFraction = 0.003
    /// 裁剪后在四周保留的安全边距比例
    private static let safetyFraction = 0.006

    /// 返回相对于原图像素坐标的裁剪矩形（原点在左上角）；不需要裁剪时返回 nil。
    static func cropRect(for image: CGImage) -> CGRect? {
        let fullWidth = image.width
        let fullHeight = image.height
        guard fullWidth >= 20, fullHeight >= 20 else { return nil }

        let scale = min(1, CGFloat(analysisMaxSide) / CGFloat(max(fullWidth, fullHeight)))
        let width = max(1, Int((CGFloat(fullWidth) * scale).rounded()))
        let height = max(1, Int((CGFloat(fullHeight) * scale).rounded()))
        guard let pixels = analysisPixels(of: image, width: width, height: height) else { return nil }
        guard let background = dominantBorderColor(pixels: pixels, width: width, height: height) else { return nil }

        let maxRowMismatch = max(1, Int(CGFloat(width) * noiseFraction))
        func isBlankRow(_ y: Int) -> Bool {
            var mismatch = 0
            let rowStart = y * width * 4
            for x in 0..<width {
                let i = rowStart + x * 4
                if !matches(pixels[i], pixels[i + 1], pixels[i + 2], background) {
                    mismatch += 1
                    if mismatch > maxRowMismatch { return false }
                }
            }
            return true
        }

        var top = 0
        while top < height && isBlankRow(top) { top += 1 }
        // 整页都是同一种颜色，不裁
        if top >= height { return nil }

        var bottom = 0
        while bottom < height - top && isBlankRow(height - 1 - bottom) { bottom += 1 }

        let yStart = top
        let yEnd = height - bottom
        guard yEnd > yStart else { return nil }

        let maxColMismatch = max(1, Int(CGFloat(yEnd - yStart) * noiseFraction))
        func isBlankColumn(_ x: Int) -> Bool {
            var mismatch = 0
            for y in yStart..<yEnd {
                let i = (y * width + x) * 4
                if !matches(pixels[i], pixels[i + 1], pixels[i + 2], background) {
                    mismatch += 1
                    if mismatch > maxColMismatch { return false }
                }
            }
            return true
        }

        var left = 0
        while left < width && isBlankColumn(left) { left += 1 }
        if left >= width { return nil }

        var right = 0
        while right < width - left && isBlankColumn(width - 1 - right) { right += 1 }

        let padX = max(1, Int((CGFloat(width) * safetyFraction).rounded()))
        let padY = max(1, Int((CGFloat(height) * safetyFraction).rounded()))
        let x0 = max(0, left - padX)
        let x1 = min(width, width - right + padX)
        let y0 = max(0, top - padY)
        let y1 = min(height, height - bottom + padY)

        let cropWidth = x1 - x0
        let cropHeight = y1 - y0
        guard cropWidth > 0, cropHeight > 0 else { return nil }
        guard cropWidth < width || cropHeight < height else { return nil }

        // 防止误判把整页裁得只剩一小块
        let keptArea = CGFloat(cropWidth * cropHeight) / CGFloat(width * height)
        guard keptArea >= 0.25,
              CGFloat(cropWidth) / CGFloat(width) >= 0.3,
              CGFloat(cropHeight) / CGFloat(height) >= 0.3 else { return nil }

        let sx = CGFloat(fullWidth) / CGFloat(width)
        let sy = CGFloat(fullHeight) / CGFloat(height)
        let px0 = max(0, Int((CGFloat(x0) * sx).rounded(.down)))
        let py0 = max(0, Int((CGFloat(y0) * sy).rounded(.down)))
        let px1 = min(fullWidth, Int((CGFloat(x1) * sx).rounded(.up)))
        let py1 = min(fullHeight, Int((CGFloat(y1) * sy).rounded(.up)))
        guard px1 > px0, py1 > py0 else { return nil }
        if px0 == 0 && py0 == 0 && px1 == fullWidth && py1 == fullHeight { return nil }
        return CGRect(x: CGFloat(px0), y: CGFloat(py0), width: CGFloat(px1 - px0), height: CGFloat(py1 - py0))
    }

    // MARK: - 像素分析

    private struct Color {
        let r: Int
        let g: Int
        let b: Int
    }

    private static func analysisPixels(of image: CGImage, width: Int, height: Int) -> [UInt8]? {
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        let ok = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress,
                  let context = CGContext(
                    data: base,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return false }
            context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
            return true
        }
        return ok ? pixels : nil
    }

    /// 从四条边的像素里找主色调（页边空白色），只接受接近纸张白或黑的颜色，避免把满版彩图误判成留白。
    private static func dominantBorderColor(pixels: [UInt8], width: Int, height: Int) -> Color? {
        var buckets: [Int: Int] = [:]
        var sampleIndices: [Int] = []
        sampleIndices.reserveCapacity(2 * (width + height))

        func add(x: Int, y: Int) {
            let i = (y * width + x) * 4
            sampleIndices.append(i)
            let r = Int(pixels[i]) >> 4
            let g = Int(pixels[i + 1]) >> 4
            let b = Int(pixels[i + 2]) >> 4
            let key = (r << 8) | (g << 4) | b
            buckets[key, default: 0] += 1
        }
        for x in 0..<width {
            add(x: x, y: 0)
            add(x: x, y: height - 1)
        }
        for y in 0..<height {
            add(x: 0, y: y)
            add(x: width - 1, y: y)
        }

        guard let best = buckets.max(by: { $0.value < $1.value }) else { return nil }
        // 边缘不够统一（满版图等）就算没有空白边
        guard Double(best.value) / Double(sampleIndices.count) >= 0.5 else { return nil }

        var sumR = 0, sumG = 0, sumB = 0, count = 0
        for i in sampleIndices {
            let r = Int(pixels[i]), g = Int(pixels[i + 1]), b = Int(pixels[i + 2])
            let key = ((r >> 4) << 8) | ((g >> 4) << 4) | (b >> 4)
            if key == best.key {
                sumR += r
                sumG += g
                sumB += b
                count += 1
            }
        }
        guard count > 0 else { return nil }
        let r = sumR / count
        let g = sumG / count
        let b = sumB / count
        let high = max(r, max(g, b))
        let low = min(r, min(g, b))
        let average = (r + g + b) / 3
        let neutral = high - low <= 60
        let light = average >= 190
        let dark = average <= 60
        guard neutral && (light || dark) else { return nil }
        return Color(r: r, g: g, b: b)
    }

    private static func matches(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ color: Color) -> Bool {
        let dr = abs(Int(r) - color.r)
        let dg = abs(Int(g) - color.g)
        let db = abs(Int(b) - color.b)
        return max(dr, max(dg, db)) <= colorTolerance
    }
}