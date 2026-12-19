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
    /// 单条边被认为是纯色空白边所需的最低占比
    private static let edgeCoverageThreshold = 0.7

    /// 返回相对于原图像素坐标的裁剪矩形（原点在左上角）；不需要裁剪时返回 nil。
    static func cropRect(for image: CGImage) -> CGRect? {
        let fullWidth = image.width
        let fullHeight = image.height
        guard fullWidth >= 20, fullHeight >= 20 else { return nil }

        let scale = min(1, CGFloat(analysisMaxSide) / CGFloat(max(fullWidth, fullHeight)))
        let width = max(1, Int((CGFloat(fullWidth) * scale).rounded()))
        let height = max(1, Int((CGFloat(fullHeight) * scale).rounded()))
        guard let pixels = analysisPixels(of: image, width: width, height: height) else { return nil }

        // 分别从四条边找候选空白色：只出现在单侧的白边/黑边（例如左半边白边）也能识别到，
        // 不再要求某一种颜色占满整圈边框的 50%。
        let backgrounds = borderBackgroundCandidates(pixels: pixels, width: width, height: height)
        guard !backgrounds.isEmpty else { return nil }

        var bestRegion: (x0: Int, y0: Int, x1: Int, y1: Int, removed: CGFloat)?
        for background in backgrounds {
            guard let region = blankBorderRegion(pixels: pixels, width: width, height: height, background: background) else { continue }
            let cropWidth = region.x1 - region.x0
            let cropHeight = region.y1 - region.y0
            guard cropWidth > 0, cropHeight > 0 else { continue }
            guard cropWidth < width || cropHeight < height else { continue }

            // 防止误判把整页裁得只剩一小块
            let keptArea = CGFloat(cropWidth * cropHeight) / CGFloat(width * height)
            guard keptArea >= 0.25,
                  CGFloat(cropWidth) / CGFloat(width) >= 0.3,
                  CGFloat(cropHeight) / CGFloat(height) >= 0.3 else { continue }

            let removed = 1 - keptArea
            if bestRegion == nil || removed > bestRegion!.removed {
                bestRegion = (region.x0, region.y0, region.x1, region.y1, removed)
            }
        }
        guard let region = bestRegion else { return nil }

        let sx = CGFloat(fullWidth) / CGFloat(width)
        let sy = CGFloat(fullHeight) / CGFloat(height)
        let px0 = max(0, Int((CGFloat(region.x0) * sx).rounded(.down)))
        let py0 = max(0, Int((CGFloat(region.y0) * sy).rounded(.down)))
        let px1 = min(fullWidth, Int((CGFloat(region.x1) * sx).rounded(.up)))
        let py1 = min(fullHeight, Int((CGFloat(region.y1) * sy).rounded(.up)))
        guard px1 > px0, py1 > py0 else { return nil }
        if px0 == 0 && py0 == 0 && px1 == fullWidth && py1 == fullHeight { return nil }
        return CGRect(x: CGFloat(px0), y: CGFloat(py0), width: CGFloat(px1 - px0), height: CGFloat(py1 - py0))
    }

    // MARK: - 空白边检测

    /// 用指定背景色从四周向内统计整行/整列为空白的宽度，返回加上安全边距后的裁剪区域（分析图像素坐标）。
    private static func blankBorderRegion(
        pixels: [UInt8],
        width: Int,
        height: Int,
        background: Color
    ) -> (x0: Int, y0: Int, x1: Int, y1: Int)? {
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
        return (x0, y0, x1, y1)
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

    /// 逐条边取主色调，筛出接近纸张白或黑的候选空白色（去重）。
    /// 不再依赖整圈边框的全局占比，单侧白边/黑边也能作为候选。
    private static func borderBackgroundCandidates(pixels: [UInt8], width: Int, height: Int) -> [Color] {
        let edges: [[Int]] = [
            (0..<width).map { $0 * 4 },                                  // 上
            (0..<width).map { ((height - 1) * width + $0) * 4 },          // 下
            (0..<height).map { $0 * width * 4 },                          // 左
            (0..<height).map { ($0 * width + width - 1) * 4 }             // 右
        ]

        func bucketKey(_ i: Int) -> Int {
            let r = Int(pixels[i]) >> 4
            let g = Int(pixels[i + 1]) >> 4
            let b = Int(pixels[i + 2]) >> 4
            return (r << 8) | (g << 4) | b
        }

        var candidates: [Color] = []
        for edge in edges where edge.count >= 8 {
            var buckets: [Int: Int] = [:]
            for i in edge { buckets[bucketKey(i), default: 0] += 1 }
            guard let best = buckets.max(by: { $0.value < $1.value }) else { continue }

            var sumR = 0, sumG = 0, sumB = 0, count = 0
            for i in edge where bucketKey(i) == best.key {
                sumR += Int(pixels[i])
                sumG += Int(pixels[i + 1])
                sumB += Int(pixels[i + 2])
                count += 1
            }
            guard count > 0 else { continue }
            let color = Color(r: sumR / count, g: sumG / count, b: sumB / count)

            // 用平均色按容差重新统计覆盖率，避免噪点把同一张纸拆进相邻色桶
            var matched = 0
            for i in edge {
                let r = Int(pixels[i]), g = Int(pixels[i + 1]), b = Int(pixels[i + 2])
                if max(abs(r - color.r), max(abs(g - color.g), abs(b - color.b))) <= colorTolerance {
                    matched += 1
                }
            }
            let coverage = Double(matched) / Double(edge.count)
            guard coverage >= edgeCoverageThreshold else { continue }
            guard isNeutralPaperOrInk(color) else { continue }
            // 不同边可能只是同一张纸的轻微色差（例如一侧带扫描阴影），
            // 保留各自算出的颜色分别验证，避免用偏暗的估计值把真正的纸色挡在容差之外。
            candidates.append(color)
        }
        return candidates
    }

    /// 只接受接近纸张白或黑的颜色，避免把满版彩图误判成留白。
    private static func isNeutralPaperOrInk(_ color: Color) -> Bool {
        let high = max(color.r, max(color.g, color.b))
        let low = min(color.r, min(color.g, color.b))
        let average = (color.r + color.g + color.b) / 3
        let neutral = high - low <= 60
        let light = average >= 190
        let dark = average <= 60
        return neutral && (light || dark)
    }

    private static func matches(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ color: Color) -> Bool {
        let dr = abs(Int(r) - color.r)
        let dg = abs(Int(g) - color.g)
        let db = abs(Int(b) - color.b)
        return max(dr, max(dg, db)) <= colorTolerance
    }
}