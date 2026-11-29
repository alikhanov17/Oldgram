import Compression
import UIKit

/// Узор обоев по умолчанию: pattern.tgv из TDLib (SVG в gzip), распакованный SVG кладём в Caches.
@MainActor
final class WallpaperPattern {
    static let shared = WallpaperPattern()
    weak var service: TelegramService?

    private(set) var svg: Data?
    private var waiters: [(Data?) -> Void] = []
    private var isLoading = false

    private static let cacheURL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("pattern-fqv01SQemVIBAAAApND8LDRUhRU.svg")

    func load(_ completion: @escaping (Data?) -> Void) {
        if let svg { return completion(svg) }
        if let cached = try? Data(contentsOf: Self.cacheURL), !cached.isEmpty {
            svg = cached
            return completion(cached)
        }
        waiters.append(completion)
        guard !isLoading, let service else { return }
        isLoading = true
        Task {
            var result: Data?
            if let path = await service.defaultPatternPath(), let raw = try? Data(contentsOf: URL(fileURLWithPath: path)) {
                result = Gzip.decompress(raw)
                if let result { try? result.write(to: Self.cacheURL) }
            }
            svg = result
            isLoading = false
            let list = waiters
            waiters = []
            list.forEach { $0(result) }
        }
    }
}

/// Готовые обои на размер экрана — WallpaperBackgroundNode для паттерна с градиентом.
enum WallpaperRenderer {
    private static var cache: [String: UIImage] = [:]
    private static let queue = DispatchQueue(label: "oldgram.wallpaper", qos: .userInitiated)

    static func cached(size: CGSize, dark: Bool) -> UIImage? { cache[key(size, dark)] }

    @MainActor
    static func render(size: CGSize, dark: Bool, completion: @escaping (UIImage) -> Void) {
        guard size.width > 0, size.height > 0 else { return }
        if let image = cache[key(size, dark)] { return completion(image) }
        WallpaperPattern.shared.load { svg in
            guard let svg else { return }
            let scale = min(2, UIScreen.main.scale)
            queue.async {
                guard let image = compose(svg: svg, size: size, scale: scale, dark: dark) else { return }
                DispatchQueue.main.async {
                    cache[key(size, dark)] = image
                    completion(image)
                }
            }
        }
    }

    private static func key(_ size: CGSize, _ dark: Bool) -> String { "\(Int(size.width))x\(Int(size.height))-\(dark)" }

    /// Night (intensity −34): чёрный фон, градиент с alpha 0.34 виден только сквозь линии узора.
    /// Day Classic (intensity 50): градиент, сверху узор чёрным в режиме soft light с alpha 0.5.
    private static func compose(svg: Data, size: CGSize, scale: CGFloat, dark: Bool) -> UIImage? {
        guard let mask = PatternRenderer.mask(svg: svg, size: size, scale: scale) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        let rect = CGRect(origin: .zero, size: size)
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let c = ctx.cgContext
            if dark {
                UIColor.black.setFill()
                c.fill(rect)
                c.saveGState()
                // Маска в координатах CG перевёрнута относительно UIKit-контекста.
                c.translateBy(x: 0, y: size.height)
                c.scaleBy(x: 1, y: -1)
                c.clip(to: rect, mask: mask)
                c.translateBy(x: 0, y: size.height)
                c.scaleBy(x: 1, y: -1)
                ChatWallpaper.darkGradient.draw(in: rect, blendMode: .normal, alpha: 0.34)
                c.restoreGState()
            } else {
                ChatWallpaper.image.draw(in: rect)
                c.saveGState()
                c.translateBy(x: 0, y: size.height)
                c.scaleBy(x: 1, y: -1)
                c.clip(to: rect, mask: mask)
                c.setBlendMode(.softLight)
                c.setAlpha(0.5)
                UIColor.black.setFill()
                c.fill(rect)
                c.restoreGState()
            }
        }
    }
}

/// SVG → маска в оттенках серого (белые линии узора на чёрном) через nanosvg.
/// Узор вписывается «aspect fill» по центру, как PatternWallpaperArguments.
enum PatternRenderer {
    static func mask(svg: Data, size: CGSize, scale: CGFloat) -> CGImage? {
        var bytes = [CChar](svg.map { CChar(bitPattern: $0) })
        bytes.append(0)
        guard let image = nsvgParse(&bytes, "px", 96) else { return nil }
        defer { nsvgDelete(image) }
        let svgSize = CGSize(width: CGFloat(image.pointee.width), height: CGFloat(image.pointee.height))
        guard svgSize.width > 0, svgSize.height > 0 else { return nil }

        let width = Int(size.width * scale), height = Int(size.height * scale)
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        let fit = max(size.width / svgSize.width, size.height / svgSize.height)
        let drawn = CGSize(width: svgSize.width * fit, height: svgSize.height * fit)
        // В CG ось Y вверх — переворачиваем, чтобы SVG (ось вниз) лёг как есть.
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: scale, y: -scale)
        ctx.translateBy(x: (size.width - drawn.width) / 2, y: (size.height - drawn.height) / 2)
        ctx.scaleBy(x: fit, y: fit)
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.setStrokeColor(gray: 1, alpha: 1)

        var shape = image.pointee.shapes
        while let s = shape {
            draw(s.pointee, in: ctx)
            shape = s.pointee.next
        }
        return ctx.makeImage()
    }

    private static func draw(_ shape: NSVGshape, in ctx: CGContext) {
        guard shape.flags & 1 != 0 else { return } // NSVG_FLAGS_VISIBLE
        let path = CGMutablePath()
        var p = shape.paths
        while let sub = p {
            let s = sub.pointee
            if s.npts > 0, let pts = s.pts {
                path.move(to: CGPoint(x: CGFloat(pts[0]), y: CGFloat(pts[1])))
                var i = 0
                while i < Int(s.npts) - 1 {
                    let o = i * 2
                    path.addCurve(to: CGPoint(x: CGFloat(pts[o + 6]), y: CGFloat(pts[o + 7])),
                                  control1: CGPoint(x: CGFloat(pts[o + 2]), y: CGFloat(pts[o + 3])),
                                  control2: CGPoint(x: CGFloat(pts[o + 4]), y: CGFloat(pts[o + 5])))
                    i += 3
                }
                if s.closed != 0 { path.closeSubpath() }
            }
            p = s.next
        }
        ctx.saveGState()
        ctx.setAlpha(CGFloat(shape.opacity))
        if shape.fill.type != 0 {
            ctx.addPath(path)
            ctx.fillPath(using: shape.fillRule == 1 ? .evenOdd : .winding)
        }
        if shape.stroke.type != 0, shape.strokeWidth > 0 {
            ctx.addPath(path)
            ctx.setLineWidth(CGFloat(shape.strokeWidth))
            ctx.setLineJoin([CGLineJoin.miter, .round, .bevel][Int(min(2, max(0, shape.strokeLineJoin)))])
            ctx.setLineCap([CGLineCap.butt, .round, .square][Int(min(2, max(0, shape.strokeLineCap)))])
            ctx.setMiterLimit(CGFloat(shape.miterLimit))
            ctx.strokePath()
        }
        ctx.restoreGState()
    }
}

/// gzip → данные: заголовок разбираем сами, тело — raw deflate через Compression (COMPRESSION_ZLIB).
enum Gzip {
    static func decompress(_ data: Data) -> Data? {
        let b = [UInt8](data)
        guard b.count > 18, b[0] == 0x1f, b[1] == 0x8b else { return data } // уже не сжат
        let flags = b[3]
        var i = 10
        if flags & 0x04 != 0 { i += 2 + (Int(b[10]) | (Int(b[11]) << 8)) }
        if flags & 0x08 != 0 { while i < b.count, b[i] != 0 { i += 1 }; i += 1 }
        if flags & 0x10 != 0 { while i < b.count, b[i] != 0 { i += 1 }; i += 1 }
        if flags & 0x02 != 0 { i += 2 }
        guard i < b.count - 8 else { return nil }
        let n = b.count
        let expected = Int(b[n - 4]) | (Int(b[n - 3]) << 8) | (Int(b[n - 2]) << 16) | (Int(b[n - 1]) << 24)
        let capacity = max(expected, (n - i) * 8)
        var out = [UInt8](repeating: 0, count: capacity)
        let written = b.withUnsafeBufferPointer { src in
            out.withUnsafeMutableBufferPointer { dst in
                compression_decode_buffer(dst.baseAddress!, capacity, src.baseAddress! + i, n - 8 - i, nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0 else { return nil }
        return Data(out.prefix(written))
    }
}
