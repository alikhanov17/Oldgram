import UIKit

/// Положение сообщения в группе подряд идущих от одного автора — определяет скругления и хвостик.
enum BubbleNeighbors: Hashable {
    case none      // одиночное: хвостик, все углы большие
    case top       // первое в группе (сверху): без хвостика, угол у хвоста снизу маленький
    case both      // в середине
    case bottom    // последнее (снизу): хвостик, угол у хвоста сверху маленький
}

/// Пузырь из ChatMessageBubbleImages.swift: основа 33×33 + 6 на хвостик, растягивается от центральной точки.
enum BubbleImages {
    static let maxRadius: CGFloat = 16
    static let minRadius: CGFloat = 8
    private static var cache: [String: UIImage] = [:]

    static func image(incoming: Bool, neighbors: BubbleNeighbors, color: UIColor) -> UIImage {
        let key = "\(incoming)-\(neighbors)-\(color.hashValue)"
        if let cached = cache[key] { return cached }

        var tl = maxRadius, tr = maxRadius, bl = maxRadius, br = maxRadius
        var tail = false
        // Радиусы для исходящего (хвост справа); для входящего зеркалим.
        switch neighbors {
        case .none: tail = true
        case .both: tr = minRadius; br = minRadius
        case .bottom: tr = minRadius; tail = true
        case .top: br = minRadius
        }

        let d: CGFloat = 33
        let strokeInset: CGFloat = 1, additional: CGFloat = 1
        let size = CGSize(width: d + 6 + strokeInset * 2 + additional * 2, height: d + strokeInset * 2 + additional * 2)
        let bottomEllipse = CGRect(x: 24, y: 16, width: 27, height: 17)
        let topEllipse = CGRect(x: 33, y: 14, width: 23, height: 21)

        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        let raw = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let c = ctx.cgContext
            if incoming {
                c.translateBy(x: size.width, y: 0)
                c.scaleBy(x: -1, y: 1)
            }
            c.translateBy(x: additional + strokeInset, y: additional + strokeInset)
            c.setFillColor(color.cgColor)
            c.move(to: CGPoint(x: 0, y: tl))
            c.addArc(tangent1End: CGPoint(x: 0, y: 0), tangent2End: CGPoint(x: tl, y: 0), radius: tl)
            c.addLine(to: CGPoint(x: d - tr, y: 0))
            c.addArc(tangent1End: CGPoint(x: d, y: 0), tangent2End: CGPoint(x: d, y: tr), radius: tr)
            c.addLine(to: CGPoint(x: d, y: d - br))
            c.addArc(tangent1End: CGPoint(x: d, y: d), tangent2End: CGPoint(x: d - br, y: d), radius: br)
            c.addLine(to: CGPoint(x: bl, y: d))
            c.addArc(tangent1End: CGPoint(x: 0, y: d), tangent2End: CGPoint(x: 0, y: d - bl), radius: bl)
            c.closePath()
            c.fillPath()

            if tail {
                c.move(to: CGPoint(x: bottomEllipse.minX, y: bottomEllipse.midY))
                c.addQuadCurve(to: CGPoint(x: bottomEllipse.midX, y: bottomEllipse.maxY), control: CGPoint(x: bottomEllipse.minX, y: bottomEllipse.maxY))
                c.addQuadCurve(to: CGPoint(x: bottomEllipse.maxX, y: bottomEllipse.midY), control: CGPoint(x: bottomEllipse.maxX, y: bottomEllipse.maxY))
                c.fillPath()
                c.fill(CGRect(x: d / 2, y: floor(d / 2), width: d / 2, height: ceil(bottomEllipse.midY) - floor(d / 2)))
                c.setBlendMode(.copy)
                c.setFillColor(UIColor.clear.cgColor)
                c.fillEllipse(in: topEllipse)
            }
        }

        let stretchX = Int(additional + strokeInset + round(d / 2)) - 1
        let stretchY = Int(additional + strokeInset + round(d / 2))
        let x = incoming ? Int(size.width) - stretchX - 1 : stretchX
        let image = raw.resizableImage(
            withCapInsets: UIEdgeInsets(top: CGFloat(stretchY), left: CGFloat(x), bottom: size.height - CGFloat(stretchY) - 1, right: size.width - CGFloat(x) - 1),
            resizingMode: .stretch
        )
        cache[key] = image
        return image
    }

    /// Картинка пузыря шире содержимого: 1pt запаса по краям + 6pt под хвост.
    static let outerInsets = UIEdgeInsets(top: 2, left: 2, bottom: 2, right: 2)
}

/// Четырёхцветный градиент обоев (GradientBackgroundNode, фаза 0). Узор поверх — в Wallpaper.swift.
enum ChatWallpaper {
    /// Day Classic: defaultBuiltinWallpaperGradientColors.
    static let dayColors: [UInt32] = [0xdbddbb, 0x6ba587, 0xd5d88d, 0x88b884]
    /// Night: defaultDarkWallpaperGradientColors.
    static let nightColors: [UInt32] = [0x598bf6, 0x7a5eef, 0xd67cff, 0xf38b58]
    private static let basePositions: [CGPoint] = [
        CGPoint(x: 0.80, y: 0.10), CGPoint(x: 0.60, y: 0.20), CGPoint(x: 0.35, y: 0.25), CGPoint(x: 0.25, y: 0.60),
        CGPoint(x: 0.20, y: 0.90), CGPoint(x: 0.40, y: 0.80), CGPoint(x: 0.65, y: 0.75), CGPoint(x: 0.75, y: 0.40),
    ]

    static let image: UIImage = generate(size: 60, phase: 0, colors: dayColors)
    static let darkGradient: UIImage = generate(size: 60, phase: 0, colors: nightColors)
    /// Пока узор не загружен, тёмная тема заливает обои чёрным (fillWithColorUntilLoaded = .black).
    static let darkImage: UIImage = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { ctx in
        UIColor.black.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    static func generate(size: Int, phase: Int, colors: [UInt32]) -> UIImage {
        var shifted = basePositions
        for _ in 0 ..< (phase % 8) { shifted.append(shifted.removeFirst()) }
        let positions = stride(from: 0, to: shifted.count, by: 2).map { shifted[$0] }
        let rgb: [(Float, Float, Float)] = colors.map {
            (Float(($0 >> 16) & 0xff) / 255, Float(($0 >> 8) & 0xff) / 255, Float($0 & 0xff) / 255)
        }
        let pts: [(Float, Float)] = positions.map { (Float($0.x), Float(1 - $0.y)) }

        var bytes = [UInt8](repeating: 255, count: size * size * 4)
        for y in 0 ..< size {
            let py = Float(y) / Float(size)
            let cy = py - 0.5
            for x in 0 ..< size {
                let px = Float(x) / Float(size)
                let cx = px - 0.5
                let dist = sqrt(cx * cx + cy * cy)
                let swirl = 0.35 * dist
                let theta = swirl * swirl * 0.8 * 8
                let s = sin(theta), co = cos(theta)
                let pixelX = max(0, min(1, 0.5 + cx * co - cy * s))
                let pixelY = max(0, min(1, 0.5 + cx * s + cy * co))
                var sum: Float = 0, r: Float = 0, g: Float = 0, b: Float = 0
                for i in 0 ..< rgb.count {
                    let dx = pixelX - pts[i].0, dy = pixelY - pts[i].1
                    var w = max(0, 0.92 - sqrt(dx * dx + dy * dy))
                    w = w * w * w
                    sum += w
                    r += w * rgb[i].0; g += w * rgb[i].1; b += w * rgb[i].2
                }
                sum = max(sum, 0.00001)
                let o = (y * size + x) * 4
                bytes[o] = UInt8(min(255, r / sum * 255))
                bytes[o + 1] = UInt8(min(255, g / sum * 255))
                bytes[o + 2] = UInt8(min(255, b / sum * 255))
            }
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        let cg = CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4,
                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                         provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
        return UIImage(cgImage: cg)
    }
}

/// Галочки статуса в пузыре (11pt) и кнопка «отправить» 33pt с той же стрелкой, что в PresentationResourcesChat.
enum ChatIcons {
    static func check(color: UIColor, double: Bool) -> UIImage {
        let size = CGSize(width: double ? 16 : 12, height: 10)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            let c = ctx.cgContext
            c.setStrokeColor(color.cgColor)
            c.setLineWidth(1.33)
            c.setLineCap(.round)
            c.setLineJoin(.round)
            c.move(to: CGPoint(x: 1, y: 5.5))
            c.addLine(to: CGPoint(x: 4.2, y: 8.8))
            c.addLine(to: CGPoint(x: 11, y: 1))
            if double {
                c.move(to: CGPoint(x: 8.6, y: 8.2))
                c.addLine(to: CGPoint(x: 9.2, y: 8.8))
                c.addLine(to: CGPoint(x: 15, y: 1))
            }
            c.strokePath()
        }
    }

    /// Светлый и тёмный варианты в одном UIImageAsset — кнопка сама перекрашивается при смене темы.
    static let sendButton: UIImage = {
        let light = sendButtonImage(TG.rgb(0x007aff))
        let dark = sendButtonImage(TG.rgb(0x3e88f7))
        let asset = UIImageAsset()
        asset.register(light, with: UITraitCollection(userInterfaceStyle: .light))
        asset.register(dark, with: UITraitCollection(userInterfaceStyle: .dark))
        return asset.image(with: UITraitCollection.current)
    }()

    private static func sendButtonImage(_ fill: UIColor) -> UIImage { UIGraphicsImageRenderer(size: CGSize(width: 33, height: 33)).image { ctx in
        let c = ctx.cgContext
        c.setFillColor(fill.cgColor)
        c.fillEllipse(in: CGRect(x: 0, y: 0, width: 33, height: 33))
        c.translateBy(x: -TG.pixel, y: 0)
        c.setStrokeColor(UIColor.white.cgColor)
        c.setFillColor(UIColor.white.cgColor)
        c.setLineWidth(2)
        c.setLineCap(.round)
        c.setLineJoin(.round)
        c.move(to: CGPoint(x: 11, y: 14.6666667))
        c.addLine(to: CGPoint(x: 16.4310816, y: 9.40016333))
        c.addCurve(to: CGPoint(x: 16.5689184, y: 9.40016333), control1: CGPoint(x: 16.4694824, y: 9.36292619), control2: CGPoint(x: 16.5305176, y: 9.36292619))
        c.addLine(to: CGPoint(x: 22, y: 14.6666667))
        c.strokePath()
        c.addPath(UIBezierPath(roundedRect: CGRect(x: 15.5, y: 9.33333333, width: 2, height: 15.6666667), cornerRadius: 1).cgPath)
        c.fillPath()
    } }
}

/// Night с акцентом 0x3e88f7: bubbleColors [0x0771ff, 0x9047ff, 0xa256bf].reversed() — сверху вниз по экрану.
enum OutgoingGradient {
    static let colors: [CGColor] = [0xa256bf, 0x9047ff, 0x0771ff].map { TG.rgb($0).cgColor }
}
