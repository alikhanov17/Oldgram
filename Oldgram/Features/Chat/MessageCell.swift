import AVFoundation
import Lottie
import UIKit

/// Действия из ячейки — обрабатывает ChatViewController.
protocol MessageCellDelegate: AnyObject {
    func openMedia(messageId: Int64, item: MessageModel.MediaItem, from view: UIView)
    func openFile(_ file: MessageModel.FileItem, messageId: Int64)
    func openLink(_ url: URL)
    func openReply(messageId: Int64)
    func revealSpoiler(messageId: Int64)
    func toggleReaction(messageId: Int64, chip: MessageModel.ReactionChip)
}

final class MessageCell: UITableViewCell, UITextViewDelegate {
    static let reuseId = "MessageCell"
    weak var delegate: MessageCellDelegate?

    let bubble = UIImageView()
    /// Исходящие в тёмной теме: градиент через весь экран, вырезанный формой пузыря (как bubbleColors в TG).
    private let bubbleGradient = CAGradientLayer()
    private let bubbleMask = UIImageView()
    private let forwardLabel = UILabel()
    private let nameLabel = UILabel()
    private let nameStatus = AnimatedEmojiView()
    private let replyView = ReplyView()
    private let mediaContainer = UIView()
    private var tiles: [MediaTileView] = []
    private let stickerView = StickerView()
    private let fileRow = FileRowView()
    private let voiceRow = VoiceRowView()
    private let textView = UITextView()
    private let statusView = StatusView()
    private var chips: [ReactionChipView] = []
    private let avatarView = UIImageView()
    private let avatarLabel = UILabel()

    private var model: MessageModel?
    var messageId: Int64? { model?.id }
    private var revealedSpoilers = false
    private let check = SelectionCheck()

    /// nil — обычный режим; иначе показываем кружок слева и сдвигаем входящие на 42.
    func setSelection(_ selected: Bool?, incoming: Bool) {
        guard let selected else {
            check.isHidden = true
            contentView.bounds.origin.x = 0
            return
        }
        check.isHidden = false
        check.isOn = selected
        let shift: CGFloat = incoming ? 42 : 0
        contentView.bounds.origin.x = -shift
        let rect = messageRect
        check.frame = CGRect(x: 10 - shift, y: rect.maxY - 28, width: 24, height: 24)
    }

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        backgroundConfiguration = .clear()
        selectionStyle = .none
        forwardLabel.numberOfLines = 2
        nameLabel.font = BubbleMetrics.nameFont

        textView.isEditable = false
        textView.isScrollEnabled = false
        textView.backgroundColor = .clear
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.delegate = self
        textView.linkTextAttributes = [:]
        textView.dataDetectorTypes = []
        // Без выделения: долгое нажатие открывает меню сообщения, как в Telegram.
        textView.isSelectable = false
        textView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(textTapped)))

        mediaContainer.clipsToBounds = true
        avatarView.layer.cornerRadius = BubbleMetrics.avatarDiameter / 2
        avatarView.clipsToBounds = true
        avatarView.contentMode = .scaleAspectFill
        avatarLabel.font = UIFont.systemFont(ofSize: floor(BubbleMetrics.avatarDiameter * 26 / 60), weight: .bold).rounded
        avatarLabel.textColor = .white
        avatarLabel.textAlignment = .center
        avatarView.addSubview(avatarLabel)

        replyView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(replyTapped)))
        fileRow.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(fileTapped)))

        bubbleGradient.colors = OutgoingGradient.colors
        bubbleGradient.isHidden = true
        bubble.layer.addSublayer(bubbleGradient)

        [bubble, forwardLabel, nameLabel, nameStatus, replyView, mediaContainer, stickerView, fileRow, voiceRow, textView, statusView, avatarView]
            .forEach(contentView.addSubview)
        // Таблица перевёрнута — переворачиваем ячейку обратно.
        contentView.transform = CGAffineTransform(scaleX: 1, y: -1)
        check.isHidden = true
        contentView.addSubview(check)

        NotificationCenter.default.addObserver(self, selector: #selector(emojiReady(_:)), name: .customEmojiReady, object: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func prepareForReuse() {
        super.prepareForReuse()
        revealedSpoilers = false
        tiles.forEach { $0.prepareForReuse() }
        stickerView.prepareForReuse()
    }

    func configure(_ m: MessageModel, layout l: MessageLayout, revealSpoilers: Bool) {
        model = m
        revealedSpoilers = revealSpoilers
        let incoming = m.incoming
        let style = traitCollection

        // Пузырь
        if let b = l.bubbleFrame {
            bubble.isHidden = false
            let o = BubbleImages.outerInsets
            bubble.frame = CGRect(x: b.minX - o.left - (incoming ? BubbleMetrics.tailWidth : 0), y: b.minY - o.top,
                                  width: b.width + o.left + o.right + BubbleMetrics.tailWidth, height: b.height + o.top + o.bottom)
            if !incoming && style.userInterfaceStyle == .dark {
                bubble.image = nil
                bubbleMask.image = BubbleImages.image(incoming: false, neighbors: m.neighbors, color: .white)
                bubbleMask.frame = bubble.bounds
                bubble.mask = bubbleMask
                bubbleGradient.isHidden = false
                updateBubbleGradient()
            } else {
                bubble.mask = nil
                bubbleGradient.isHidden = true
                let fill = (incoming ? BubbleMetrics.incomingFill : BubbleMetrics.outgoingFill).resolvedColor(with: style)
                bubble.image = BubbleImages.image(incoming: incoming, neighbors: m.neighbors, color: fill)
            }
        } else {
            bubble.isHidden = true
        }

        // Пересылка
        if let from = m.forwardFrom, let f = l.forwardFrame {
            forwardLabel.isHidden = false
            let accent = BubbleMetrics.accent(incoming)
            let s = NSMutableAttributedString(string: "Переслано от\n", attributes: [.font: BubbleMetrics.replyFont, .foregroundColor: accent])
            s.append(NSAttributedString(string: from, attributes: [.font: BubbleMetrics.replyNameFont, .foregroundColor: accent]))
            forwardLabel.attributedText = s
            forwardLabel.frame = f
        } else {
            forwardLabel.isHidden = true
        }

        // Имя автора и его эмодзи-статус
        if let name = m.senderName, let f = l.nameFrame {
            nameLabel.isHidden = false
            nameLabel.text = name
            nameLabel.textColor = TG.rgb(m.senderColor)
            let w = BubbleMetrics.nameFont.lineHeight
            let statusWidth: CGFloat = m.senderEmojiStatus != nil ? 22 : 0
            nameLabel.frame = CGRect(x: f.minX, y: f.minY, width: f.width - statusWidth, height: f.height)
            if let id = m.senderEmojiStatus {
                nameStatus.isHidden = false
                nameStatus.set(id: id)
                nameStatus.frame = CGRect(x: nameLabel.frame.maxX + 3, y: f.minY + (f.height - w) / 2, width: 17, height: 17)
            } else {
                nameStatus.isHidden = true
            }
        } else {
            nameLabel.isHidden = true
            nameStatus.isHidden = true
        }

        // Ответ
        if let r = m.reply, let f = l.replyFrame {
            replyView.isHidden = false
            replyView.frame = f
            replyView.configure(r, incoming: incoming)
        } else {
            replyView.isHidden = true
        }

        configureMedia(m, l)

        // Текст
        var text: RichText? = m.text
        var placeholder = false
        if case .placeholder(let s)? = m.media {
            text = MessageMapper_plain(s)
            placeholder = true
        }
        if let t = text, let f = l.textFrame {
            textView.isHidden = false
            let font = m.bigEmojiCount.map(MessageLayout.bigEmojiFont) ?? (placeholder ? BubbleMetrics.placeholderFont : BubbleMetrics.textFont)
            let color = placeholder ? BubbleMetrics.date(incoming) : BubbleMetrics.text
            textView.attributedText = t.attributed(font: font, color: color, linkColor: BubbleMetrics.link(m.incoming),
                                                   revealSpoilers: revealSpoilers, emojiSize: m.bigEmojiCount != nil ? font.pointSize * 1.15 : 20)
            textView.frame = CGRect(x: f.minX, y: f.minY, width: f.width + 2, height: f.height)
        } else {
            textView.isHidden = true
        }

        while chips.count < m.reactions.count {
            let c = ReactionChipView()
            c.addTarget(self, action: #selector(chipTapped(_:)), for: .touchUpInside)
            chips.append(c)
            contentView.addSubview(c)
        }
        for (i, c) in chips.enumerated() {
            if i < m.reactions.count, i < l.reactionFrames.count {
                c.isHidden = false
                c.tag = i
                c.frame = l.reactionFrames[i]
                c.configure(m.reactions[i], incoming: incoming)
            } else {
                c.isHidden = true
            }
        }

        statusView.configure(m, onMedia: l.statusOnMedia)
        statusView.frame = l.statusFrame

        // Аватар автора в группе
        if let a = m.avatar, let f = l.avatarFrame {
            avatarView.isHidden = false
            avatarView.frame = f
            if let image = AvatarImageCache.image(at: a.path) {
                avatarView.image = image
                avatarLabel.isHidden = true
            } else {
                avatarView.image = Self.gradient(a.colorIndex)
                avatarLabel.isHidden = false
                avatarLabel.text = AvatarView.initials(a.title)
                avatarLabel.frame = avatarView.bounds
            }
        } else {
            avatarView.isHidden = true
        }
    }

    private func configureMedia(_ m: MessageModel, _ l: MessageLayout) {
        mediaContainer.isHidden = true
        stickerView.isHidden = true
        fileRow.isHidden = true
        voiceRow.isHidden = true
        guard let media = m.media else { return }

        switch media {
        case .photo(let item), .video(let item), .gif(let item):
            guard let f = l.mediaFrame else { return }
            layoutTiles(count: 1, frame: f, corners: l.mediaCorners)
            tiles[0].frame = mediaContainer.bounds
            tiles[0].configure(item, kind: Self.kind(media), round: false)
            wireTap(tiles[0], item)
        case .album(let items):
            guard let f = l.mediaFrame else { return }
            layoutTiles(count: items.count, frame: f, corners: l.mediaCorners)
            for (i, item) in items.enumerated() where i < l.tiles.count {
                tiles[i].frame = l.tiles[i]
                tiles[i].configure(item, kind: item.isVideo ? .video : .photo, round: false)
                wireTap(tiles[i], item)
            }
        case .videoNote(let item):
            guard let f = l.mediaFrame else { return }
            layoutTiles(count: 1, frame: f, corners: .init(tl: f.width / 2, tr: f.width / 2, bl: f.width / 2, br: f.width / 2))
            tiles[0].frame = mediaContainer.bounds
            tiles[0].configure(item, kind: .videoNote, round: true)
            tiles[0].setSoundPlayback(m.isPlayingNote, messageId: m.id)
            wireTap(tiles[0], item)
        case .sticker(let s):
            guard let f = l.mediaFrame else { return }
            stickerView.isHidden = false
            stickerView.frame = f
            stickerView.configure(s)
        case .file(let file):
            guard let f = l.fileFrame else { return }
            fileRow.isHidden = false
            fileRow.frame = f
            fileRow.configure(file, incoming: m.incoming)
        case .voice(let v):
            guard let f = l.fileFrame else { return }
            voiceRow.isHidden = false
            voiceRow.frame = f
            voiceRow.configure(v, incoming: m.incoming)
        case .placeholder:
            break
        }
    }

    private func layoutTiles(count: Int, frame: CGRect, corners: MessageLayout.Corners) {
        mediaContainer.isHidden = false
        mediaContainer.frame = frame
        let mask = CAShapeLayer()
        mask.path = UIBezierPath(rect: CGRect(origin: .zero, size: frame.size), corners: corners).cgPath
        mediaContainer.layer.mask = mask
        while tiles.count < count {
            let t = MediaTileView()
            tiles.append(t)
            mediaContainer.addSubview(t)
        }
        for (i, t) in tiles.enumerated() { t.isHidden = i >= count }
    }

    private func wireTap(_ tile: MediaTileView, _ item: MessageModel.MediaItem) {
        tile.onTap = { [weak self, weak tile] in
            guard let self, let tile, let m = self.model else { return }
            self.delegate?.openMedia(messageId: m.id, item: item, from: tile)
        }
    }

    private static func kind(_ media: MessageModel.Media) -> MediaTileView.Kind {
        switch media {
        case .video: return .video
        case .gif: return .gif
        default: return .photo
        }
    }

    // MARK: Нажатия

    func textView(_ textView: UITextView, shouldInteractWith URL: URL, in characterRange: NSRange, interaction: UITextItemInteraction) -> Bool {
        delegate?.openLink(URL)
        return false
    }

    /// Нажатие по спойлеру открывает его; остальное — ссылки обрабатывает UITextView.
    @objc private func textTapped(_ g: UITapGestureRecognizer) {
        guard let m = model else { return }
        let point = g.location(in: textView)
        let manager = textView.layoutManager
        let index = manager.characterIndex(for: point, in: textView.textContainer, fractionOfDistanceBetweenInsertionPoints: nil)
        guard index < textView.attributedText.length else { return }
        let glyph = manager.boundingRect(forGlyphRange: NSRange(location: index, length: 1), in: textView.textContainer)
        guard glyph.insetBy(dx: -4, dy: -4).contains(point) else { return }
        let attrs = textView.attributedText.attributes(at: index, effectiveRange: nil)
        if attrs[.spoiler] != nil, !revealedSpoilers {
            delegate?.revealSpoiler(messageId: m.id)
        } else if let url = attrs[.link] as? URL {
            delegate?.openLink(url)
        } else if attrs[.spoiler] != nil {
            delegate?.revealSpoiler(messageId: m.id)
        }
    }

    @objc private func chipTapped(_ sender: ReactionChipView) {
        guard let m = model, sender.tag < m.reactions.count else { return }
        delegate?.toggleReaction(messageId: m.id, chip: m.reactions[sender.tag])
    }

    /// Где на экране значок реакции — для эффекта после выбора.
    func reactionIconFrame(emoji: String?, customEmojiId: Int64?, in target: UIView) -> CGRect? {
        guard let m = model else { return nil }
        for (i, c) in chips.enumerated() where !c.isHidden && i < m.reactions.count {
            let r = m.reactions[i]
            if r.emoji == emoji && r.customEmojiId == customEmojiId {
                return c.convert(c.iconFrame, to: target)
            }
        }
        return nil
    }

    /// Градиент привязан к окну: при прокрутке пузырь «едет» по нему, как в Telegram.
    func updateBubbleGradient() {
        guard !bubbleGradient.isHidden, let window else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bubbleGradient.frame = bubble.convert(window.bounds, from: window)
        CATransaction.commit()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateBubbleGradient()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateBubbleGradient()
    }

    /// Область сообщения на экране — для меню по долгому нажатию.
    var messageRect: CGRect {
        var r = CGRect.null
        for v in [bubble, mediaContainer, stickerView, statusView] + (chips as [UIView]) where !v.isHidden { r = r.union(v.frame) }
        if bubble.isHidden, !textView.isHidden { r = r.union(textView.frame) }
        return r.isNull ? contentView.bounds : r
    }

    @objc private func replyTapped() {
        if let r = model?.reply { delegate?.openReply(messageId: r.messageId) }
    }

    @objc private func fileTapped() {
        guard let m = model, case .file(let f)? = m.media else { return }
        delegate?.openFile(f, messageId: m.id)
    }

    @objc private func emojiReady(_ note: Notification) {
        guard let m = model, let id = note.userInfo?["id"] as? Int64 else { return }
        let inText = m.text?.entities.contains { $0.kind == .customEmoji(id) } ?? false
        if inText {
            // Размеры вложений фиксированные — достаточно пересобрать строку.
            if let t = m.text {
                let font = m.bigEmojiCount.map(MessageLayout.bigEmojiFont) ?? BubbleMetrics.textFont
                textView.attributedText = t.attributed(font: font, color: BubbleMetrics.text, linkColor: BubbleMetrics.link(m.incoming),
                                                       revealSpoilers: revealedSpoilers, emojiSize: m.bigEmojiCount != nil ? font.pointSize * 1.15 : 20)
            }
        }
    }

    private static var gradients: [Int: UIImage] = [:]
    static func gradient(_ index: Int) -> UIImage {
        let i = abs(index) % TG.avatarGradients.count
        if let g = gradients[i] { return g }
        let colors = TG.avatarGradients[i]
        let image = UIGraphicsImageRenderer(size: CGSize(width: 37, height: 37)).image { ctx in
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [TG.rgb(colors.1).cgColor, TG.rgb(colors.0).cgColor] as CFArray, locations: [0, 1])!
            ctx.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: 37), options: [])
        }
        gradients[i] = image
        return image
    }
}

// MARK: - Время и галочки

final class StatusView: UIView {
    private let pill = UIView()
    private let label = UILabel()
    private let checks = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        pill.backgroundColor = UIColor(white: 0, alpha: 0.3)
        pill.layer.cornerRadius = 9
        addSubview(pill)
        label.font = BubbleMetrics.dateFont
        addSubview(label)
        addSubview(checks)
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(_ m: MessageModel, onMedia: Bool) {
        pill.isHidden = !onMedia
        let color = onMedia ? UIColor.white : BubbleMetrics.date(m.incoming)
        label.text = MessageLayout.timeText(m)
        label.textColor = color
        let resolved = (onMedia ? UIColor.white : BubbleMetrics.check(m.incoming)).resolvedColor(with: traitCollection)
        switch m.status {
        case .sent, .read:
            checks.isHidden = false
            checks.image = ChatIcons.check(color: resolved, double: m.status == .read)
        case .pending:
            checks.isHidden = false
            checks.image = UIImage(systemName: "clock", withConfiguration: UIImage.SymbolConfiguration(pointSize: 10))?.withTintColor(resolved, renderingMode: .alwaysOriginal)
        case .failed:
            checks.isHidden = false
            checks.image = UIImage(systemName: "exclamationmark.circle.fill")?.withTintColor(.systemRed, renderingMode: .alwaysOriginal)
        case .none:
            checks.isHidden = true
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        pill.frame = bounds
        let inset: CGFloat = pill.isHidden ? 0 : 6
        let checksWidth: CGFloat = checks.isHidden ? 0 : 18
        let h = ceil(BubbleMetrics.dateFont.lineHeight)
        let y = (bounds.height - h) / 2
        label.frame = CGRect(x: inset, y: y, width: bounds.width - inset * 2 - checksWidth, height: h)
        checks.frame = CGRect(x: bounds.width - inset - 16, y: y + 3, width: 16, height: 10)
        checks.contentMode = .center
    }
}

// MARK: - Ответ

/// Блок ответа: скруглённая подложка цвета автора (alpha 0.1), полоска 3pt слева, имя и текст 14pt.
final class ReplyView: UIView {
    private let bar = UIView()
    private let name = UILabel()
    private let text = UILabel()
    private let thumb = UIImageView()
    private var thumbRef: FileRef?

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 6
        layer.cornerCurve = .continuous
        clipsToBounds = true
        name.font = BubbleMetrics.replyNameFont
        text.font = BubbleMetrics.replyFont
        thumb.contentMode = .scaleAspectFill
        thumb.clipsToBounds = true
        thumb.layer.cornerRadius = 4
        [bar, name, text, thumb].forEach(addSubview)
        NotificationCenter.default.addObserver(self, selector: #selector(fileUpdated(_:)), name: .fileUpdated, object: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(_ r: MessageModel.Reply, incoming: Bool) {
        let color = r.color == 0 ? BubbleMetrics.accent(incoming).resolvedColor(with: traitCollection) : TG.rgb(r.color)
        backgroundColor = color.withAlphaComponent(0.1)
        bar.backgroundColor = color
        name.textColor = color
        name.text = r.name
        text.text = r.text
        text.textColor = BubbleMetrics.text
        thumbRef = r.thumb
        thumb.isHidden = r.thumb == nil
        loadThumb()
        setNeedsLayout()
    }

    private func loadThumb() {
        guard let ref = thumbRef else { return }
        if let path = FileCenter.shared.path(ref) {
            thumb.image = UIImage(contentsOfFile: path)
        } else {
            thumb.image = nil
            FileCenter.shared.request(ref, priority: 8)
        }
    }

    @objc private func fileUpdated(_ note: Notification) {
        if let id = note.userInfo?["id"] as? Int, id == thumbRef?.id { loadThumb() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        bar.frame = CGRect(x: 0, y: 0, width: 3, height: bounds.height)
        let left: CGFloat = thumb.isHidden ? 8 : 8 + 32 + 6
        thumb.frame = CGRect(x: 8, y: 4, width: 32, height: 32)
        name.frame = CGRect(x: left, y: 3, width: bounds.width - left - 6, height: 17)
        text.frame = CGRect(x: left, y: 20, width: bounds.width - left - 6, height: 17)
    }
}

private extension UIFont {
    var rounded: UIFont {
        guard let d = fontDescriptor.withDesign(.rounded) else { return self }
        return UIFont(descriptor: d, size: pointSize)
    }
}

// MARK: - Плашки дат и служебных сообщений

/// Плашка даты и служебных сообщений: высота 22, поля 6, Medium 13 белым на затемнении, по центру.
final class ServiceCell: UITableViewCell {
    static let reuseId = "ServiceCell"
    static let height: CGFloat = 34

    private let pill = UIView()
    private let label = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        backgroundConfiguration = .clear()
        selectionStyle = .none
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = .white
        label.numberOfLines = 0
        label.textAlignment = .center
        pill.backgroundColor = UIColor(white: 0, alpha: 0.2)
        pill.layer.cornerCurve = .continuous
        contentView.addSubview(pill)
        pill.addSubview(label)
        contentView.transform = CGAffineTransform(scaleX: 1, y: -1)
    }

    required init?(coder: NSCoder) { fatalError() }

    static func height(text: String, width: CGFloat) -> CGFloat {
        let size = (text as NSString).boundingRect(with: CGSize(width: width - 60, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin,
                                                    attributes: [.font: UIFont.systemFont(ofSize: 13, weight: .medium)], context: nil)
        return max(height, ceil(size.height) + 6 + 12)
    }

    func configure(text: String, width: CGFloat, height: CGFloat) {
        label.text = text
        let size = label.sizeThatFits(CGSize(width: width - 60, height: .greatestFiniteMagnitude))
        let pillHeight = max(22, ceil(size.height) + 6)
        let pillWidth = ceil(size.width) + 12
        pill.frame = CGRect(x: floor((width - pillWidth) / 2), y: floor((height - pillHeight) / 2), width: pillWidth, height: pillHeight)
        pill.layer.cornerRadius = pillHeight > 22 ? 11 : pillHeight / 2
        label.frame = pill.bounds.insetBy(dx: 6, dy: 3)
    }
}

/// Плашка реакции: выбранная — залита акцентом с белым числом, иначе акцент α0.1.
final class ReactionChipView: UIControl {
    private let emoji = UILabel()
    private let image = UIImageView()
    private let count = UILabel()
    private var avatarViews: [UIImageView] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = ReactionChipMetrics.height / 2
        emoji.font = .systemFont(ofSize: 17)
        emoji.textAlignment = .center
        image.contentMode = .scaleAspectFit
        count.font = ReactionChipMetrics.font
        [emoji, image, count].forEach { $0.isUserInteractionEnabled = false; addSubview($0) }
        NotificationCenter.default.addObserver(self, selector: #selector(assetsUpdated), name: .reactionAssetsUpdated, object: nil)
    }

    private var chip: MessageModel.ReactionChip?

    @objc private func assetsUpdated() { updateIcon() }

    /// Значок — первый кадр centerAnimation (как ReactionButtonComponent), пока не скачан — обычный эмодзи.
    private func updateIcon() {
        guard let c = chip else { return }
        if let id = c.customEmojiId {
            emoji.isHidden = true
            image.isHidden = false
            image.image = CustomEmojiCache.image(id)
        } else if let e = c.emoji, let icon = ReactionAssets.shared.icon(e, size: 40) {
            emoji.isHidden = true
            image.isHidden = false
            image.image = icon
        } else {
            emoji.isHidden = false
            image.isHidden = true
            emoji.text = c.emoji ?? "⭐️"
        }
    }

    /// Рамка значка в координатах ячейки — туда проигрывается эффект после выбора.
    var iconFrame: CGRect { image.isHidden ? emoji.frame : image.frame }

    required init?(coder: NSCoder) { fatalError() }

    func configure(_ c: MessageModel.ReactionChip, incoming: Bool) {
        let accent = BubbleMetrics.control(incoming).resolvedColor(with: traitCollection)
        backgroundColor = c.isChosen ? accent : accent.withAlphaComponent(incoming ? 0.1 : 0.12)
        count.textColor = c.isChosen ? BubbleMetrics.controlGlyph(incoming).resolvedColor(with: traitCollection) : accent
        count.text = "\(c.count)"
        count.isHidden = !c.avatars.isEmpty
        while avatarViews.count < c.avatars.count {
            let v = UIImageView()
            v.clipsToBounds = true
            v.layer.cornerRadius = ReactionChipMetrics.avatarSize / 2
            v.layer.borderWidth = 1.5
            v.contentMode = .scaleAspectFill
            v.isUserInteractionEnabled = false
            avatarViews.append(v)
            addSubview(v)
        }
        for (i, v) in avatarViews.enumerated() {
            v.isHidden = i >= c.avatars.count
            guard i < c.avatars.count else { continue }
            let a = c.avatars[i]
            v.image = AvatarImageCache.image(at: a.path) ?? MessageCell.gradient(a.colorIndex)
            v.layer.borderColor = (backgroundColor ?? .clear).cgColor
        }
        chip = c
        updateIcon()
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        emoji.frame = CGRect(x: 8, y: 5, width: 20, height: 20)
        image.frame = emoji.frame
        count.frame = CGRect(x: 32, y: 0, width: bounds.width - 32 - 8, height: bounds.height)
        let s = ReactionChipMetrics.avatarSize
        for (i, v) in avatarViews.enumerated() {
            v.frame = CGRect(x: 32 + CGFloat(i) * (s - 6), y: (bounds.height - s) / 2, width: s, height: s)
        }
    }
}

/// Кружок выбора 24pt: пустой с рамкой или залитый акцентом с галочкой.
final class SelectionCheck: UIView {
    var isOn = false { didSet { setNeedsDisplay() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
        let r = bounds.insetBy(dx: 1, dy: 1)
        if isOn {
            TG.accentUI.setFill()
            UIBezierPath(ovalIn: r).fill()
            let p = UIBezierPath()
            p.move(to: CGPoint(x: r.minX + 6.5, y: r.midY + 0.5))
            p.addLine(to: CGPoint(x: r.midX - 1.5, y: r.maxY - 7))
            p.addLine(to: CGPoint(x: r.maxX - 6, y: r.minY + 7.5))
            UIColor.white.setStroke()
            p.lineWidth = 1.8
            p.lineCapStyle = .round
            p.lineJoinStyle = .round
            p.stroke()
        } else {
            UIColor(white: 1, alpha: 0.6).setFill()
            UIBezierPath(ovalIn: r).fill()
            UIColor.white.setStroke()
            let p = UIBezierPath(ovalIn: r)
            p.lineWidth = 1.5
            p.stroke()
        }
    }
}

/// Нижняя панель режима выбора: «Удалить» слева, «Переслать» справа — как ChatMessageSelectionInputPanelNode.
final class SelectionPanelView: UIView {
    var onDelete: (() -> Void)?
    var onForward: (() -> Void)?
    private let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
    private let tint = UIView()
    private let separator = UIView()
    private let delete = UIButton(type: .system)
    private let forward = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(blur)
        tint.backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? TG.rgb(0x1d1d1d, 0.9) : TG.rgb(0xf2f2f2, 0.9) }
        addSubview(tint)
        separator.backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? TG.rgb(0x545458, 0.55) : TG.rgb(0xb2b2b2) }
        addSubview(separator)
        delete.setImage(UIImage(named: "CtxDelete"), for: .normal)
        delete.tintColor = TG.rgb(0xff3b30)
        delete.addAction(UIAction { [weak self] _ in self?.onDelete?() }, for: .touchUpInside)
        forward.setImage(UIImage(named: "CtxForward"), for: .normal)
        forward.tintColor = TG.accentUI
        forward.addAction(UIAction { [weak self] _ in self?.onForward?() }, for: .touchUpInside)
        addSubview(delete)
        addSubview(forward)
        setEnabled(false)
    }

    required init?(coder: NSCoder) { fatalError() }

    func setEnabled(_ on: Bool) {
        delete.isEnabled = on
        forward.isEnabled = on
        delete.alpha = on ? 1 : 0.4
        forward.alpha = on ? 1 : 0.4
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        blur.frame = bounds
        tint.frame = bounds
        separator.frame = CGRect(x: 0, y: 0, width: bounds.width, height: TG.pixel)
        delete.frame = CGRect(x: 4, y: 0, width: 54, height: 47)
        forward.frame = CGRect(x: bounds.width - 58, y: 0, width: 54, height: 47)
    }
}
