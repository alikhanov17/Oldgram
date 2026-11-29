import UIKit

/// Константы ChatMessageItemLayoutConstants.compact.
enum BubbleMetrics {
    static let edgeInset: CGFloat = 3
    static let compactInset: CGFloat = 36
    static let textInsets = UIEdgeInsets(top: 6 + TG.pixel, left: 11, bottom: 6 - TG.pixel, right: 11)
    static let tailWidth: CGFloat = 6
    static let minSize = CGSize(width: 40, height: 35)
    static let avatarDiameter: CGFloat = 37
    static let avatarInset: CGFloat = 8 + 37 + 3
    static let mergedSpacing: CGFloat = 2
    static let groupSpacing: CGFloat = 6
    /// image.maxDimensions / minDimensions.
    static let mediaMax = CGSize(width: 300, height: 380)
    static let mediaMin = CGSize(width: 170, height: 74)
    static let mediaInset: CGFloat = 2
    static let stickerMax: CGFloat = 160
    /// ChatMessageItemLayoutConstants.compact.instantVideo; при проигрывании — min(404, ширина − 20).
    static let videoNoteSize: CGFloat = 212
    static let fileRowHeight: CGFloat = 44

    static let textFont = UIFont.systemFont(ofSize: 17)
    static let placeholderFont = UIFont.italicSystemFont(ofSize: 17)
    static let dateFont = UIFont.systemFont(ofSize: 11)
    static let nameFont = UIFont.systemFont(ofSize: 14, weight: .semibold)
    static let replyFont = UIFont.systemFont(ofSize: 14)
    static let replyNameFont = UIFont.systemFont(ofSize: 14, weight: .semibold)
    static let fileTitleFont = UIFont.systemFont(ofSize: 16)
    static let fileSubtitleFont = UIFont.systemFont(ofSize: 13)

    /// Тёмная: incoming 0x1D1D1D α0.9 поверх обоев; исходящие — градиент bubbleColors (OutgoingGradient),
    /// а этот цвет — его середина, для мест без градиента.
    static let incomingFill = UIColor { $0.userInterfaceStyle == .dark ? TG.rgb(0x1d1d1d, 0.9) : TG.rgb(0xffffff) }
    static let outgoingFill = UIColor { $0.userInterfaceStyle == .dark ? TG.rgb(0x9047ff) : TG.rgb(0xe1ffc7) }
    static let incomingDate = UIColor { $0.userInterfaceStyle == .dark ? TG.rgb(0xffffff, 0.5) : TG.rgb(0x525252, 0.6) }
    static let outgoingDate = UIColor { $0.userInterfaceStyle == .dark ? TG.rgb(0xffffff, 0.5) : TG.rgb(0x008c09, 0.8) }
    static let outgoingCheck = UIColor { $0.userInterfaceStyle == .dark ? TG.rgb(0xffffff) : TG.rgb(0x008c09, 0.8) }
    static let text = UIColor { $0.userInterfaceStyle == .dark ? .white : .black }
    static let incomingLink = UIColor { $0.userInterfaceStyle == .dark ? TG.rgb(0x3e88f7) : TG.rgb(0x004bad) }
    static let outgoingLink = UIColor { $0.userInterfaceStyle == .dark ? TG.rgb(0xffffff) : TG.rgb(0x004bad) }
    static let incomingAccent = UIColor { $0.userInterfaceStyle == .dark ? TG.rgb(0x3e88f7) : TG.rgb(0x007aff) }
    static let outgoingAccent = UIColor { $0.userInterfaceStyle == .dark ? TG.rgb(0xffffff) : TG.rgb(0x00a700) }
    static let incomingControl = UIColor { $0.userInterfaceStyle == .dark ? TG.rgb(0x3e88f7) : TG.rgb(0x007aff) }
    static let outgoingControl = UIColor { $0.userInterfaceStyle == .dark ? TG.rgb(0xffffff) : TG.rgb(0x3fc33b) }
    /// Глиф на кнопке-кружке (play, файл): в тёмных исходящих кружок белый, значок — цвета пузыря.
    static let incomingControlGlyph = UIColor.white
    static let outgoingControlGlyph = UIColor { $0.userInterfaceStyle == .dark ? TG.rgb(0x9047ff) : .white }
    static let incomingFileTitle = UIColor { $0.userInterfaceStyle == .dark ? TG.rgb(0x3e88f7) : TG.rgb(0x0b8bed) }
    static let outgoingFileTitle = UIColor { $0.userInterfaceStyle == .dark ? TG.rgb(0xffffff) : TG.rgb(0x3faa3c) }
    static let incomingFileSubtitle = UIColor { $0.userInterfaceStyle == .dark ? TG.rgb(0xffffff, 0.5) : TG.rgb(0x999999) }
    static let outgoingFileSubtitle = UIColor { $0.userInterfaceStyle == .dark ? TG.rgb(0xffffff, 0.5) : TG.rgb(0x6fb26a) }
    static let incomingWaveInactive = UIColor { $0.userInterfaceStyle == .dark ? TG.rgb(0xffffff, 0.3) : TG.rgb(0xcacaca) }
    static let outgoingWaveInactive = UIColor { $0.userInterfaceStyle == .dark ? TG.rgb(0xffffff, 0.3) : TG.rgb(0x93d987) }

    /// Цвета имён авторов в группах (по accentColorId).
    static let nameColors: [UInt32] = [0xe1564e, 0xe58f1b, 0x7f62d6, 0x3ca83d, 0x2aa5b4, 0x3b8fd6, 0xc7509d]

    static func date(_ incoming: Bool) -> UIColor { incoming ? incomingDate : outgoingDate }
    static func accent(_ incoming: Bool) -> UIColor { incoming ? incomingAccent : outgoingAccent }
    static func control(_ incoming: Bool) -> UIColor { incoming ? incomingControl : outgoingControl }
    static func controlGlyph(_ incoming: Bool) -> UIColor { incoming ? incomingControlGlyph : outgoingControlGlyph }
    static func link(_ incoming: Bool) -> UIColor { incoming ? incomingLink : outgoingLink }
    static func check(_ incoming: Bool) -> UIColor { incoming ? incomingDate : outgoingCheck }
}

/// Раскладка одного сообщения: считается один раз на ширину и кэшируется.
struct MessageLayout {
    var height: CGFloat = 0
    var bubbleFrame: CGRect?
    var forwardFrame: CGRect?
    var nameFrame: CGRect?
    var replyFrame: CGRect?
    var mediaFrame: CGRect?
    var tiles: [CGRect] = []
    var mediaCorners = Corners()
    var fileFrame: CGRect?
    var textFrame: CGRect?
    var reactionFrames: [CGRect] = []
    var statusFrame: CGRect = .zero
    var statusOnMedia = false
    var avatarFrame: CGRect?

    struct Corners: Equatable {
        var tl: CGFloat = 0, tr: CGFloat = 0, bl: CGFloat = 0, br: CGFloat = 0
    }

    static func make(_ m: MessageModel, width: CGFloat, topSpacing: CGFloat) -> MessageLayout {
        var l = MessageLayout()
        let pad = BubbleMetrics.textInsets
        let leftReserve: CGFloat = m.reservesAvatarSpace ? BubbleMetrics.avatarInset : 0
        let maxBubble = width - BubbleMetrics.compactInset - BubbleMetrics.edgeInset - leftReserve
        let maxContent = maxBubble - pad.left - pad.right - BubbleMetrics.tailWidth
        let status = statusSize(m)

        func xFor(_ w: CGFloat) -> CGFloat {
            m.incoming ? BubbleMetrics.edgeInset + leftReserve + BubbleMetrics.tailWidth
                : width - BubbleMetrics.edgeInset - BubbleMetrics.tailWidth - w
        }
        func avatar(bottom: CGFloat) {
            if m.avatar != nil {
                l.avatarFrame = CGRect(x: BubbleMetrics.edgeInset + 5, y: bottom - BubbleMetrics.avatarDiameter,
                                       width: BubbleMetrics.avatarDiameter, height: BubbleMetrics.avatarDiameter)
            }
        }

        // --- Без пузыря: стикер, кружочек, крупные эмодзи.
        if let media = m.media, media.isBubbleless {
            var size: CGSize
            switch media {
            case .sticker(let s):
                size = fit(CGSize(width: max(1, s.width), height: max(1, s.height)), into: CGSize(width: BubbleMetrics.stickerMax, height: BubbleMetrics.stickerMax))
            default:
                let side = m.isPlayingNote ? min(404, width - 20) : BubbleMetrics.videoNoteSize
                size = CGSize(width: side, height: side)
            }
            size = CGSize(width: floor(size.width), height: floor(size.height))
            let x = m.isPlayingNote ? floor((width - size.width) / 2) : xFor(size.width)
            l.mediaFrame = CGRect(x: x, y: topSpacing, width: size.width, height: size.height)
            let pill = CGSize(width: status.width + 12, height: 18)
            l.statusFrame = CGRect(x: x + size.width - pill.width, y: topSpacing + size.height - pill.height, width: pill.width, height: pill.height)
            l.statusOnMedia = true
            l.height = topSpacing + size.height
            avatar(bottom: l.height)
            return l
        }
        if let count = m.bigEmojiCount, let text = m.text {
            let font = bigEmojiFont(count)
            let attributed = text.attributed(font: font, color: BubbleMetrics.text, linkColor: BubbleMetrics.link(m.incoming), revealSpoilers: true, emojiSize: font.pointSize * 1.15)
            let (size, _, _) = measure(attributed, width: maxContent)
            let x = xFor(size.width)
            l.textFrame = CGRect(x: x, y: topSpacing, width: size.width, height: size.height)
            let pill = CGSize(width: status.width + 12, height: 18)
            l.statusFrame = CGRect(x: x + size.width - pill.width, y: topSpacing + size.height + 2, width: pill.width, height: pill.height)
            l.statusOnMedia = true
            l.height = l.statusFrame.maxY
            avatar(bottom: l.height)
            return l
        }

        // --- Пузырь.
        let visualSize = m.media.flatMap { visualMediaSize($0, maxWidth: maxBubble - BubbleMetrics.mediaInset * 2) }
        let bubbleWidthFixed = visualSize.map { $0.width + BubbleMetrics.mediaInset * 2 }
        let textMax = bubbleWidthFixed.map { $0 - pad.left - pad.right } ?? maxContent

        var contentWidth: CGFloat = 0
        var y = topSpacing
        let hasHeader = m.forwardFrom != nil || m.senderName != nil || m.reply != nil
        if hasHeader { y += pad.top }

        if let forward = m.forwardFrom {
            let w = min(textMax, max(textWidth("Переслано от", BubbleMetrics.replyFont), textWidth(forward, BubbleMetrics.replyNameFont)))
            l.forwardFrame = CGRect(x: 0, y: y, width: ceil(w), height: 36)
            contentWidth = max(contentWidth, w)
            y += 38
        }
        if let name = m.senderName {
            let w = min(textMax, textWidth(name, BubbleMetrics.nameFont) + (m.senderEmojiStatus != nil ? 22 : 0))
            l.nameFrame = CGRect(x: 0, y: y, width: ceil(w), height: 18)
            contentWidth = max(contentWidth, w)
            y += 19
        }
        if let reply = m.reply {
            let thumb: CGFloat = reply.thumb != nil ? 36 : 0
            let w = min(textMax, max(textWidth(reply.name, BubbleMetrics.replyNameFont), textWidth(reply.text, BubbleMetrics.replyFont)) + 14 + thumb)
            l.replyFrame = CGRect(x: 0, y: y + 1, width: max(ceil(w), 60), height: 40)
            contentWidth = max(contentWidth, w)
            y += 46
        }

        var mediaBottomNeedsStatus = false
        if let media = m.media {
            switch media {
            case .photo, .video, .gif, .album:
                guard let size = visualSize else { break }
                y += hasHeader ? 2 : BubbleMetrics.mediaInset
                l.mediaFrame = CGRect(x: BubbleMetrics.mediaInset, y: y, width: size.width, height: size.height)
                if case .album(let items) = media { l.tiles = mosaic(items, width: size.width).0 }
                y += size.height
                if m.text == nil {
                    y += BubbleMetrics.mediaInset
                    mediaBottomNeedsStatus = true
                } else {
                    y += pad.top
                }
            case .file(let f):
                y += hasHeader ? 4 : 9
                let w = min(textMax, 54 + max(textWidth(f.name, BubbleMetrics.fileTitleFont), textWidth(f.subtitle, BubbleMetrics.fileSubtitleFont) + 10 + status.width))
                l.fileFrame = CGRect(x: 0, y: y, width: max(w, 180), height: BubbleMetrics.fileRowHeight)
                contentWidth = max(contentWidth, l.fileFrame!.width)
                y += BubbleMetrics.fileRowHeight + (m.text == nil ? 6 : 6)
            case .voice(let v):
                y += hasHeader ? 4 : 9
                let wave = min(textMax - 54, max(120, 100 + CGFloat(v.duration) * 3))
                let w = 54 + max(wave, 60 + status.width)
                l.fileFrame = CGRect(x: 0, y: y, width: min(textMax, w), height: BubbleMetrics.fileRowHeight)
                contentWidth = max(contentWidth, l.fileFrame!.width)
                y += BubbleMetrics.fileRowHeight + 6
            case .placeholder, .sticker, .videoNote:
                break
            }
        }

        // Текст (или подпись к медиа, или курсивная подпись непоказываемого типа).
        var textModel = m.text
        var placeholder = false
        if case .placeholder(let s)? = m.media {
            textModel = MessageMapper_plain(s)
            placeholder = true
        }
        var lastLine: CGFloat = 0
        var lineCount = 0
        if let t = textModel {
            if !hasHeader && l.mediaFrame == nil && l.fileFrame == nil { y += pad.top }
            let attributed = t.attributed(font: placeholder ? BubbleMetrics.placeholderFont : BubbleMetrics.textFont,
                                          color: BubbleMetrics.text, linkColor: BubbleMetrics.link(m.incoming), revealSpoilers: false)
            let (size, last, lines) = measure(attributed, width: textMax)
            l.textFrame = CGRect(x: 0, y: y, width: size.width, height: size.height)
            contentWidth = max(contentWidth, size.width)
            lastLine = last
            lineCount = lines
            y += size.height
        }

        // Реакции — плашки 30pt под текстом, переносятся по строкам; время встаёт в конец последней.
        if !m.reactions.isEmpty {
            if mediaBottomNeedsStatus { mediaBottomNeedsStatus = false; y += pad.top - BubbleMetrics.mediaInset }
            else if l.textFrame != nil || l.fileFrame != nil { y += 6 }
            else if !hasHeader { y += pad.top }
            var x: CGFloat = 0
            var rowY = y
            for chip in m.reactions {
                let w = ReactionChipMetrics.width(chip)
                if x > 0 && x + w > textMax { x = 0; rowY += ReactionChipMetrics.height + 6 }
                l.reactionFrames.append(CGRect(x: x, y: rowY, width: w, height: ReactionChipMetrics.height))
                x += w + 6
            }
            contentWidth = max(contentWidth, l.reactionFrames.map(\.maxX).max() ?? 0)
            lastLine = x - 6
            y = rowY + ReactionChipMetrics.height
        }

        // Время: в конце последней строки, иначе отдельной строкой; на медиа без подписи — плашкой.
        var statusInline = false
        if !m.reactions.isEmpty {
            if lastLine + 8 + status.width <= textMax {
                contentWidth = max(contentWidth, lastLine + 8 + status.width)
            } else {
                contentWidth = max(contentWidth, status.width)
                y += status.height + 2
            }
        } else if l.textFrame != nil {
            let inline = lastLine + 6 + status.width
            if inline <= textMax {
                contentWidth = max(contentWidth, inline)
                statusInline = true
                _ = lineCount
            } else {
                contentWidth = max(contentWidth, status.width)
                y += status.height
            }
        } else if l.fileFrame != nil {
            statusInline = true
        } else if !mediaBottomNeedsStatus {
            contentWidth = max(contentWidth, status.width)
            y += status.height
        }

        let bubbleWidth = bubbleWidthFixed ?? max(BubbleMetrics.minSize.width, ceil(contentWidth) + pad.left + pad.right)
        let bottomPad: CGFloat = mediaBottomNeedsStatus ? 0 : pad.bottom
        let bubbleHeight = max(BubbleMetrics.minSize.height, ceil(y - topSpacing) + bottomPad)
        let x = xFor(bubbleWidth)
        let bubble = CGRect(x: x, y: topSpacing, width: bubbleWidth, height: bubbleHeight)
        l.bubbleFrame = bubble

        // Переводим локальные x в координаты ячейки.
        func place(_ r: CGRect?) -> CGRect? { r.map { CGRect(x: bubble.minX + pad.left + $0.minX, y: $0.minY, width: $0.width, height: $0.height) } }
        l.forwardFrame = place(l.forwardFrame)
        l.nameFrame = place(l.nameFrame)
        l.replyFrame = place(l.replyFrame)
        l.fileFrame = place(l.fileFrame).map { CGRect(x: $0.minX - 2, y: $0.minY, width: bubble.width - pad.left - pad.right + 2, height: $0.height) }
        l.textFrame = place(l.textFrame)
        l.reactionFrames = l.reactionFrames.compactMap { place($0) }
        if let mf = l.mediaFrame {
            l.mediaFrame = CGRect(x: bubble.minX + mf.minX, y: mf.minY, width: mf.width, height: mf.height)
            let big = BubbleImages.maxRadius - 2, small = BubbleImages.minRadius - 2
            let n = m.neighbors
            // Скругления медиа повторяют пузырь там, где нет заголовка/подписи.
            let tailSideTop: CGFloat = (n == .both || n == .bottom) ? small : big
            let tailSideBottom: CGFloat = (n == .both || n == .top) ? small : big
            var c = Corners()
            if !hasHeader {
                c.tl = m.incoming ? tailSideTop : big
                c.tr = m.incoming ? big : tailSideTop
            }
            if m.text == nil {
                c.bl = m.incoming ? tailSideBottom : big
                c.br = m.incoming ? big : tailSideBottom
            }
            l.mediaCorners = c
        }

        if mediaBottomNeedsStatus, let mf = l.mediaFrame {
            let pill = CGSize(width: status.width + 12, height: 18)
            l.statusFrame = CGRect(x: mf.maxX - 6 - pill.width, y: mf.maxY - 6 - pill.height, width: pill.width, height: pill.height)
            l.statusOnMedia = true
        } else if let ff = l.fileFrame, l.textFrame == nil, m.reactions.isEmpty {
            l.statusFrame = CGRect(x: bubble.maxX - pad.right + 3 - status.width, y: ff.maxY - status.height - 1, width: status.width, height: status.height)
        } else {
            l.statusFrame = CGRect(x: bubble.maxX - pad.right + 3 - status.width, y: bubble.maxY - 5 - status.height, width: status.width, height: status.height)
        }
        _ = statusInline

        l.height = bubble.maxY
        avatar(bottom: l.height)
        return l
    }

    // MARK: Размеры медиа

    static func visualMediaSize(_ media: MessageModel.Media, maxWidth: CGFloat) -> CGSize? {
        let limit = CGSize(width: min(BubbleMetrics.mediaMax.width, maxWidth), height: BubbleMetrics.mediaMax.height)
        switch media {
        case .photo(let i), .video(let i), .gif(let i):
            var s = fit(CGSize(width: max(1, i.width), height: max(1, i.height)), into: limit)
            s.width = min(limit.width, max(BubbleMetrics.mediaMin.width, s.width))
            s.height = max(BubbleMetrics.mediaMin.height, s.height)
            return CGSize(width: floor(s.width), height: floor(s.height))
        case .album(let items):
            return mosaic(items, width: limit.width).1
        default:
            return nil
        }
    }

    static func fit(_ size: CGSize, into box: CGSize) -> CGSize {
        let scale = min(box.width / size.width, box.height / size.height)
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    /// Мозаика альбома: строки по 1–3, высота строки из суммы пропорций, промежуток 2.
    static func mosaic(_ items: [MessageModel.MediaItem], width: CGFloat) -> ([CGRect], CGSize) {
        let gap: CGFloat = 2
        let aspects = items.map { CGFloat(max(1, $0.width)) / CGFloat(max(1, $0.height)) }
        var rows: [[Int]] = []
        switch items.count {
        case 1: rows = [[0]]
        case 2: rows = [[0, 1]]
        case 3: rows = aspects[0] > 1.2 ? [[0], [1, 2]] : [[0, 1, 2]]
        case 4: rows = aspects[0] > 1.2 ? [[0], [1, 2, 3]] : [[0, 1], [2, 3]]
        default:
            var i = 0
            var take = items.count % 3 == 1 ? 2 : 3
            while i < items.count {
                let n = min(take, items.count - i)
                rows.append(Array(i ..< i + n))
                i += n
                take = (items.count - i) == 4 ? 2 : 3
            }
        }
        var frames = [CGRect](repeating: .zero, count: items.count)
        var y: CGFloat = 0
        for row in rows {
            let sum = row.reduce(CGFloat(0)) { $0 + aspects[$1] }
            let available = width - gap * CGFloat(row.count - 1)
            let h = floor(min(row.count == 1 ? 300 : 220, max(80, available / sum)))
            var x: CGFloat = 0
            for (k, idx) in row.enumerated() {
                let w = k == row.count - 1 ? width - x : floor(available * aspects[idx] / sum)
                frames[idx] = CGRect(x: x, y: y, width: w, height: h)
                x += w + gap
            }
            y += h + gap
        }
        return (frames, CGSize(width: width, height: y - gap))
    }

    static func bigEmojiFont(_ count: Int) -> UIFont {
        .systemFont(ofSize: count == 1 ? 52 : count == 2 ? 44 : 38)
    }

    // MARK: Текст

    static func timeText(_ m: MessageModel) -> String { m.isEdited ? "изм. " + m.time : m.time }

    static func statusSize(_ m: MessageModel) -> CGSize {
        let date = (timeText(m) as NSString).size(withAttributes: [.font: BubbleMetrics.dateFont])
        let checks: CGFloat = (!m.incoming && m.status != .none) ? 5 + 13 : 0
        return CGSize(width: ceil(date.width) + checks, height: ceil(date.height))
    }

    static func textWidth(_ s: String, _ font: UIFont) -> CGFloat {
        ceil((s as NSString).size(withAttributes: [.font: font]).width)
    }

    /// Размер, ширина последней строки и число строк — через TextKit.
    static func measure(_ s: NSAttributedString, width: CGFloat) -> (CGSize, CGFloat, Int) {
        let storage = NSTextStorage(attributedString: s)
        let container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        let manager = NSLayoutManager()
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        manager.ensureLayout(for: container)
        let used = manager.usedRect(for: container)
        var last: CGFloat = 0
        var lines = 0
        manager.enumerateLineFragments(forGlyphRange: NSRange(location: 0, length: manager.numberOfGlyphs)) { _, usedRect, _, _, _ in
            last = usedRect.width
            lines += 1
        }
        return (CGSize(width: ceil(used.width), height: ceil(used.height)), last, lines)
    }
}

func MessageMapper_plain(_ s: String) -> RichText { RichText(text: s, entities: []) }

extension UIBezierPath {
    /// Прямоугольник с разными радиусами углов.
    convenience init(rect r: CGRect, corners c: MessageLayout.Corners) {
        self.init()
        move(to: CGPoint(x: r.minX + c.tl, y: r.minY))
        addLine(to: CGPoint(x: r.maxX - c.tr, y: r.minY))
        addArc(withCenter: CGPoint(x: r.maxX - c.tr, y: r.minY + c.tr), radius: c.tr, startAngle: -.pi / 2, endAngle: 0, clockwise: true)
        addLine(to: CGPoint(x: r.maxX, y: r.maxY - c.br))
        addArc(withCenter: CGPoint(x: r.maxX - c.br, y: r.maxY - c.br), radius: c.br, startAngle: 0, endAngle: .pi / 2, clockwise: true)
        addLine(to: CGPoint(x: r.minX + c.bl, y: r.maxY))
        addArc(withCenter: CGPoint(x: r.minX + c.bl, y: r.maxY - c.bl), radius: c.bl, startAngle: .pi / 2, endAngle: .pi, clockwise: true)
        addLine(to: CGPoint(x: r.minX, y: r.minY + c.tl))
        addArc(withCenter: CGPoint(x: r.minX + c.tl, y: r.minY + c.tl), radius: c.tl, startAngle: .pi, endAngle: -.pi / 2, clockwise: true)
        close()
    }
}

/// Плашка реакции: эмодзи 20, число Semibold 13, высота 30, скругление по высоте.
enum ReactionChipMetrics {
    static let height: CGFloat = 30
    static let font = UIFont.systemFont(ofSize: 13, weight: .semibold)

    static let avatarSize: CGFloat = 22

    static func width(_ c: MessageModel.ReactionChip) -> CGFloat {
        if !c.avatars.isEmpty {
            return 8 + 20 + 4 + avatarSize + CGFloat(c.avatars.count - 1) * (avatarSize - 6) + 4
        }
        return 8 + 20 + 4 + ceil(("\(c.count)" as NSString).size(withAttributes: [.font: font]).width) + 10
    }
}
