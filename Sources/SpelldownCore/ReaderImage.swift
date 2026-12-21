import CoreGraphics
import Foundation

/// RGBA8 copy of a picture, row 0 at the top.
struct ReaderImage {
    let width: Int
    let height: Int
    var pixels: [UInt8]

    init?(_ image: CGImage, maxSide: Int = 2560) {
        let scale = min(1, Double(maxSide) / Double(max(image.width, image.height)))
        let w = Int((Double(image.width) * scale).rounded())
        let h = Int((Double(image.height) * scale).rounded())
        guard w >= 64, h >= 64, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let ok = data.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            ctx.interpolationQuality = scale < 1 ? .medium : .none
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        width = w
        height = h
        pixels = data
    }

    /// Bilinear sample at a continuous position (pixel centers are at +0.5).
    @inline(__always)
    func sample(_ x: Double, _ y: Double) -> SIMD3<Float> {
        let fx = min(max(x - 0.5, 0), Double(width - 1) - 0.001)
        let fy = min(max(y - 0.5, 0), Double(height - 1) - 0.001)
        let x0 = Int(fx), y0 = Int(fy)
        let ax = Float(fx - Double(x0)), ay = Float(fy - Double(y0))
        let i = (y0 * width + x0) * 4
        let j = i + width * 4
        return pixels.withUnsafeBufferPointer { p in
            @inline(__always) func rgb(_ k: Int) -> SIMD3<Float> {
                SIMD3(Float(p[k]), Float(p[k + 1]), Float(p[k + 2]))
            }
            let top = rgb(i) * (1 - ax) + rgb(i + 4) * ax
            let bottom = rgb(j) * (1 - ax) + rgb(j + 4) * ax
            return top * (1 - ay) + bottom * ay
        }
    }
}

@inline(__always)
func readerLuma(_ c: SIMD3<Float>) -> Float { 0.299 * c.x + 0.587 * c.y + 0.114 * c.z }
