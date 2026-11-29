import UIKit

extension NSAttributedString.Key {
    static let customEmojiId = NSAttributedString.Key("oldgram.customEmojiId")
    static let spoiler = NSAttributedString.Key("oldgram.spoiler")
}

/// Текст с разметкой Telegram, независимый от моделей TDLib.
struct RichText: Hashable {
    enum Kind: Hashable {
        case bold, italic, underline, strike, code, pre, spoiler, quote
        case url(String), mention(String), hashtag, email, phone
        case mentionName(Int64)
        case customEmoji(Int64)
    }

    struct Entity: Hashable {
        let kind: Kind
        let range: NSRange
    }

    let text: String
    let entities: [Entity]

    var isEmpty: Bool { text.isEmpty }

    /// Ссылки — linkTextColor 0x004bad (днём), спойлеры — серой плашкой до нажатия.
    func attributed(font: UIFont, color: UIColor, linkColor: UIColor, revealSpoilers: Bool, emojiSize: CGFloat = 20) -> NSAttributedString {
        let s = NSMutableAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        let full = NSRange(location: 0, length: s.length)
        // Премиум-эмодзи заменяем в конце, от хвоста к началу, чтобы диапазоны не съезжали.
        var emojis: [(NSRange, Int64)] = []

        for e in entities {
            guard let r = full.intersection(e.range), r.length > 0 else { continue }
            switch e.kind {
            case .bold: s.applyTrait(.traitBold, range: r, base: font)
            case .italic: s.applyTrait(.traitItalic, range: r, base: font)
            case .underline: s.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: r)
            case .strike: s.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: r)
            case .code, .pre:
                s.addAttribute(.font, value: UIFont.monospacedSystemFont(ofSize: font.pointSize - 1, weight: .regular), range: r)
            case .quote:
                let p = NSMutableParagraphStyle()
                p.firstLineHeadIndent = 10
                p.headIndent = 10
                s.addAttribute(.paragraphStyle, value: p, range: r)
            case .spoiler:
                s.addAttribute(.spoiler, value: true, range: r)
                if !revealSpoilers {
                    s.addAttribute(.foregroundColor, value: UIColor.clear, range: r)
                    s.addAttribute(.backgroundColor, value: color.withAlphaComponent(0.22), range: r)
                }
            case .url(let u):
                let url = URL(string: u.contains("://") ? u : "https://" + u)
                if let url { s.addAttribute(.link, value: url, range: r) }
                s.addAttribute(.foregroundColor, value: linkColor, range: r)
            case .mention(let name):
                if let url = URL(string: "https://t.me/" + name.trimmingCharacters(in: CharacterSet(charactersIn: "@"))) {
                    s.addAttribute(.link, value: url, range: r)
                }
                s.addAttribute(.foregroundColor, value: linkColor, range: r)
            case .email:
                if let url = URL(string: "mailto:" + (text as NSString).substring(with: r)) { s.addAttribute(.link, value: url, range: r) }
                s.addAttribute(.foregroundColor, value: linkColor, range: r)
            case .phone:
                let digits = (text as NSString).substring(with: r).filter { $0.isNumber || $0 == "+" }
                if let url = URL(string: "tel:" + digits) { s.addAttribute(.link, value: url, range: r) }
                s.addAttribute(.foregroundColor, value: linkColor, range: r)
            case .hashtag, .mentionName:
                s.addAttribute(.foregroundColor, value: linkColor, range: r)
            case .customEmoji(let id):
                emojis.append((r, id))
            }
        }

        for (r, id) in emojis.sorted(by: { $0.0.location > $1.0.location }) {
            let attachment = NSTextAttachment()
            attachment.image = CustomEmojiCache.image(id) ?? Self.blank
            attachment.bounds = CGRect(x: 0, y: font.descender - 1, width: emojiSize, height: emojiSize)
            let piece = NSMutableAttributedString(attachment: attachment)
            piece.addAttribute(.customEmojiId, value: id, range: NSRange(location: 0, length: piece.length))
            piece.addAttribute(.font, value: font, range: NSRange(location: 0, length: piece.length))
            s.replaceCharacters(in: r, with: piece)
        }
        return s
    }

    private static let blank = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { _ in }

    /// Только эмодзи (1–3 штуки) — Telegram показывает их крупно без пузыря.
    var emojiOnlyCount: Int? {
        let customCount = entities.filter { if case .customEmoji = $0.kind { return true }; return false }.count
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed.count <= 3 else { return nil }
        let allEmoji = trimmed.unicodeScalars.allSatisfy { $0.properties.isEmojiPresentation || $0.properties.isEmoji && $0.value > 0x238C || $0.value == 0x200D || $0.value == 0xFE0F }
        guard allEmoji, !trimmed.unicodeScalars.contains(where: { $0.isASCII }) else { return nil }
        if customCount > 0 && customCount != trimmed.count { return nil }
        return trimmed.count
    }
}

/// Доступ к картинкам премиум-эмодзи из UIKit-кода (всегда главный поток).
enum CustomEmojiCache {
    static func image(_ id: Int64) -> UIImage? {
        MainActor.assumeIsolated { CustomEmojiStore.shared.image(id) }
    }
}

private extension NSMutableAttributedString {
    func applyTrait(_ trait: UIFontDescriptor.SymbolicTraits, range: NSRange, base: UIFont) {
        enumerateAttribute(.font, in: range) { value, sub, _ in
            let current = (value as? UIFont) ?? base
            let traits = current.fontDescriptor.symbolicTraits.union(trait)
            if let d = current.fontDescriptor.withSymbolicTraits(traits) {
                addAttribute(.font, value: UIFont(descriptor: d, size: current.pointSize), range: sub)
            }
        }
    }
}
