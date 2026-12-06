import Foundation
import CoreGraphics
import CoreVideo
import CoreImage
import TFTDomain

public struct HUDFrameFingerprint: Equatable, Sendable {
    public let shopBuckets: [UInt8]
    public let centerBuckets: [UInt8]
    public let topBuckets: [UInt8]

    public init(shopBuckets: [UInt8], centerBuckets: [UInt8], topBuckets: [UInt8] = []) {
        self.shopBuckets = shopBuckets
        self.centerBuckets = centerBuckets
        self.topBuckets = topBuckets
    }

    public static func meanAbsDiff(_ a: [UInt8], _ b: [UInt8]) -> Double {
        let n = min(a.count, b.count)
        guard n > 0 else { return 255.0 }
        var sum = 0
        for i in 0..<n {
            sum += abs(Int(a[i]) - Int(b[i]))
        }
        return Double(sum) / Double(n)
    }
}

public enum ShopGridPixelDetector {
    /// Computes an ultra-compact (< 0.25ms) top-down grayscale fingerprint across the Shop strip & Center Augment zone
    /// so unchanged frames skip Vision OCR completely while Shop-only rolls trigger 160ms Turbo ROI OCR.
    public static func computeFingerprint(in cgImage: CGImage) -> HUDFrameFingerprint? {
        let sampleW = 64
        let sampleH = 32
        var buf = [UInt8](repeating: 0, count: sampleW * sampleH)
        guard let ctx = CGContext(
            data: &buf,
            width: sampleW,
            height: sampleH,
            bitsPerComponent: 8,
            bytesPerRow: sampleW,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return nil
        }

        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: sampleW, height: sampleH))
        return buildFingerprint(fromTopDownLuma: buf, width: sampleW, height: sampleH)
    }

    /// Zero-GPU direct BGRA pointer sampling (< 0.05ms CPU) directly from a ScreenCaptureKit `CVPixelBuffer`
    /// so unchanged frames skip `CIContext.createCGImage` Metal blits and Vision OCR completely.
    public static func computeFingerprint(in pixelBuffer: CVPixelBuffer, topTrimRatio: Double = 0.0) -> HUDFrameFingerprint? {
        let format = CVPixelBufferGetPixelFormatType(pixelBuffer)
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        guard width >= 64, height >= 32 else { return nil }

        let sampleW = 64
        let sampleH = 32
        let trimRows = Int(Double(height) * max(0.0, min(0.15, topTrimRatio)))
        let effH = max(32, height - trimRows)

        if format == kCVPixelFormatType_32BGRA {
            CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
            guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else { return nil }
            let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
            let ptr = base.assumingMemoryBound(to: UInt8.self)

            var buf = [UInt8](repeating: 0, count: sampleW * sampleH)
            for vy in 0..<sampleH {
                let srcY = min(height - 1, trimRows + Int((Double(vy) + 0.5) / Double(sampleH) * Double(effH)))
                let rowOffset = srcY * bytesPerRow
                for vx in 0..<sampleW {
                    let srcX = min(width - 1, Int((Double(vx) + 0.5) / Double(sampleW) * Double(width)))
                    let px = rowOffset + srcX * 4
                    let b = Int(ptr[px])
                    let g = Int(ptr[px + 1])
                    let r = Int(ptr[px + 2])
                    buf[vy * sampleW + vx] = UInt8((r * 77 + g * 150 + b * 29) >> 8)
                }
            }
            return buildFingerprint(fromTopDownLuma: buf, width: sampleW, height: sampleH)
        }

        // Fallback for non-BGRA pixel formats
        let ciImg = CIImage(cvPixelBuffer: pixelBuffer)
        let ctx = CIContext(options: [.cacheIntermediates: false])
        guard let cgImg = ctx.createCGImage(ciImg, from: CGRect(x: 0, y: 0, width: width, height: height - trimRows)) else {
            return nil
        }
        return computeFingerprint(in: cgImg)
    }

    private static func buildFingerprint(fromTopDownLuma buf: [UInt8], width sampleW: Int, height sampleH: Int) -> HUDFrameFingerprint {
        // Shop card + Lv/Gold band: rows 26..<32 (~yTop 0.81..1.00), cols 10..<55 (~x 0.16..0.86)
        var shop: [UInt8] = []
        shop.reserveCapacity(45)
        for x in 10..<55 {
            var s = 0
            for y in 26..<32 {
                s += Int(buf[y * sampleW + x])
            }
            shop.append(UInt8(s / 6))
        }

        // Center augment zone: 4x4 pooled grid across rows 11..<21 (~yTop 0.34..0.66), cols 12..<52
        var center: [UInt8] = []
        center.reserveCapacity(16)
        for ry in 0..<4 {
            let y0 = 11 + ry * 2
            let y1 = min(21, y0 + 2)
            for rx in 0..<4 {
                let x0 = 12 + rx * 10
                let x1 = min(52, x0 + 10)
                var s = 0
                var cnt = 0
                for y in y0..<y1 {
                    for x in x0..<x1 {
                        s += Int(buf[y * sampleW + x])
                        cnt += 1
                    }
                }
                center.append(UInt8(s / max(1, cnt)))
            }
        }

        // Top Stage / Clock indicator band: 8 pooled buckets across rows 0..<3, cols 24..<40
        var top: [UInt8] = []
        top.reserveCapacity(8)
        for rx in 0..<8 {
            let x0 = 24 + rx * 2
            var s = 0
            for y in 0..<min(3, sampleH) {
                s += Int(buf[y * sampleW + x0]) + Int(buf[y * sampleW + x0 + 1])
            }
            top.append(UInt8(s / 6))
        }

        return HUDFrameFingerprint(shopBuckets: shop, centerBuckets: center, topBuckets: top)
    }

    /// Detects the 5-slot TFT Shop card strip in the bottom 19% of any captured game CGImage
    /// by downsampling to a single compact grayscale buffer and locating the 4 periodic vertical gutters
    /// separating the 5 equal-width cards (< 1ms CPU on Apple Silicon).
    public static func detectShopGrid(in cgImage: CGImage) -> DetectedShopGridBounds? {
        let fullW = cgImage.width
        let fullH = cgImage.height
        guard fullW >= 640, fullH >= 360 else { return nil }

        let stripNormTop = 0.80
        let stripNormHeight = 0.198
        let cropRect = CGRect(
            x: 0,
            y: Int(Double(fullH) * stripNormTop),
            width: fullW,
            height: max(20, Int(Double(fullH) * stripNormHeight))
        )
        guard let stripImage = cgImage.cropping(to: cropRect) else { return nil }

        let sampleW = 360
        let sampleH = 48
        var topDownBuf = [UInt8](repeating: 0, count: sampleW * sampleH)
        guard let topCtx = CGContext(
            data: &topDownBuf,
            width: sampleW,
            height: sampleH,
            bitsPerComponent: 8,
            bytesPerRow: sampleW,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return nil
        }
        topCtx.interpolationQuality = .low
        topCtx.draw(stripImage, in: CGRect(x: 0, y: 0, width: sampleW, height: sampleH))

        // Scan column brightness across the card body band (rows 12..34 inside strip)
        let rowStart = 12
        let rowEnd = 34
        var colLuma = [Double](repeating: 0, count: sampleW)
        for x in 0..<sampleW {
            var sum = 0
            for y in rowStart..<rowEnd {
                sum += Int(topDownBuf[y * sampleW + x])
            }
            colLuma[x] = Double(sum) / Double(rowEnd - rowStart)
        }

        // Search for 4 periodic dark separator gutters g0 + j * stride (j = 0..3)
        // Left edge of slot 0 is g0 - stride. Card 0 center is g0 - stride * 0.5.
        let minStride = Int(Double(sampleW) * 0.078)
        let maxStride = Int(Double(sampleW) * 0.128)
        let minG0 = Int(Double(sampleW) * 0.25)
        let maxG0 = Int(Double(sampleW) * 0.44)

        var bestScore = 0.0
        var bestG0 = 0
        var bestStride = 0

        for stride in minStride...maxStride {
            for g0 in minG0...maxG0 {
                let g3 = g0 + 3 * stride
                guard g3 + stride / 2 < Int(Double(sampleW) * 0.88),
                      g0 - stride / 2 > Int(Double(sampleW) * 0.16) else {
                    continue
                }

                // Every individual gutter j must be noticeably darker than both adjacent cards
                // to prevent random board/arena textures from producing a false shop grid lock.
                var gutterSum = 0.0
                var allGuttersValid = true
                for j in 0..<4 {
                    let gx = g0 + j * stride
                    let localMin = min(colLuma[gx - 1], min(colLuma[gx], colLuma[gx + 1]))
                    let leftMid = g0 - stride + j * stride + stride / 2
                    let rightMid = g0 + j * stride + stride / 2
                    let leftLuma = (colLuma[leftMid - 2] + colLuma[leftMid] + colLuma[leftMid + 2]) / 3.0
                    let rightLuma = (colLuma[rightMid - 2] + colLuma[rightMid] + colLuma[rightMid + 2]) / 3.0
                    if min(leftLuma, rightLuma) - localMin < 8.0 {
                        allGuttersValid = false
                        break
                    }
                    gutterSum += localMin
                }
                guard allGuttersValid else { continue }
                let gutterAvg = gutterSum / 4.0

                var centerSum = 0.0
                for c in 0..<5 {
                    let cx = g0 - stride + c * stride + stride / 2
                    centerSum += (colLuma[cx - 2] + colLuma[cx] + colLuma[cx + 2]) / 3.0
                }
                let centerAvg = centerSum / 5.0

                let contrast = centerAvg - gutterAvg
                if contrast > bestScore {
                    bestScore = contrast
                    bestG0 = g0
                    bestStride = stride
                }
            }
        }

        // Require meaningful visual contrast between card interiors and dark separators
        guard bestScore >= 18.0, bestStride > 0 else { return nil }

        let strideNorm = Double(bestStride) / Double(sampleW)
        let firstCenterNormX = (Double(bestG0) - Double(bestStride) * 0.5) / Double(sampleW)
        let cardWidthNorm = strideNorm * 0.95

        // Detect top & bottom horizontal edge of cards inside the shop X span
        let spanStart = max(0, bestG0 - bestStride)
        let spanEnd = min(sampleW - 1, bestG0 + 4 * bestStride)
        var rowEnergy = [Double](repeating: 0, count: sampleH)
        for y in 1..<(sampleH - 1) {
            var diffSum = 0.0
            for x in spanStart...spanEnd {
                let above = Double(topDownBuf[(y - 1) * sampleW + x])
                let below = Double(topDownBuf[(y + 1) * sampleW + x])
                diffSum += abs(below - above)
            }
            rowEnergy[y] = diffSum / Double(max(1, spanEnd - spanStart + 1))
        }

        let topRow = (4..<(sampleH / 2)).max(by: { rowEnergy[$0] < rowEnergy[$1] }) ?? 12
        let botRow = ((sampleH - 12)..<(sampleH - 1)).max(by: { rowEnergy[$0] < rowEnergy[$1] }) ?? (sampleH - 3)

        let cardTopNormY = stripNormTop + (Double(topRow) / Double(sampleH)) * stripNormHeight
        let cardBottomNormY = stripNormTop + (Double(botRow) / Double(sampleH)) * stripNormHeight
        let aspectH = cardWidthNorm * (148.0 / 192.0) * (Double(fullW) / Double(fullH))
        let clampedBottom = min(0.996, max(0.90, cardBottomNormY))
        let resolvedTop = abs((clampedBottom - cardTopNormY) - aspectH) < 0.035 ? cardTopNormY : (clampedBottom - aspectH)

        let confidence = min(0.84, max(0.65, 0.55 + bestScore / 55.0))
        return DetectedShopGridBounds(
            firstSlotCenterNormX: firstCenterNormX,
            slotStrideNormX: strideNorm,
            cardWidthNorm: cardWidthNorm,
            cardTopNormY: resolvedTop,
            cardBottomNormY: clampedBottom,
            confidence: confidence
        )
    }
}
