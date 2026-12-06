import Foundation
import CoreGraphics
import TFTDomain

public struct HUDFrameFingerprint: Equatable, Sendable {
    public let shopBuckets: [UInt8]
    public let centerBuckets: [UInt8]

    public init(shopBuckets: [UInt8], centerBuckets: [UInt8]) {
        self.shopBuckets = shopBuckets
        self.centerBuckets = centerBuckets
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

        return HUDFrameFingerprint(shopBuckets: shop, centerBuckets: center)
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

                // Gutters should be darker than the midpoints of all 5 cards
                var gutterSum = 0.0
                for j in 0..<4 {
                    let gx = g0 + j * stride
                    let localMin = min(colLuma[gx - 1], min(colLuma[gx], colLuma[gx + 1]))
                    gutterSum += localMin
                }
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
        guard bestScore >= 10.0, bestStride > 0 else { return nil }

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

        let confidence = min(0.95, max(0.65, 0.55 + bestScore / 45.0))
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
