import Lottie
import QuickLook
import SafariServices
import SwiftUI
import TDLibKit
import UIKit

/// Экран переписки. Таблица перевёрнута: строка 0 — самое новое сообщение у поля ввода,
/// старые подгружаются при прокрутке вверх, а новые не сдвигают то, что читаешь.
final class ChatViewController: UIViewController, UITableViewDataSource, UITableViewDelegate, MessageCellDelegate {
    private enum Row {
        case message(MessageModel, spacing: CGFloat)
        case date(String)
        case service(String)
    }

    private let chatId: Int64
    private unowned let service: TelegramService
    private let state: ChatScreenState
    private var selected: Set<Int64> = []
    private let selectionPanel = SelectionPanelView()
    private var history: ChatHistory!
    private var rows: [Row] = []
    private var layoutCache: [Int64: (CGFloat, MessageModel, CGFloat, MessageLayout)] = [:]
    private var replied: [Int64: Message] = [:]
    private var requestedReplies: Set<Int64> = []
    private var revealedSpoilers: Set<Int64> = []
    private var filePreview: FilePreview?

    private enum Compose { case reply(Int64), edit(Int64) }
    private var compose: Compose?

    private let wallpaper = UIImageView()
    private let table = UITableView(frame: .zero, style: .plain)
    private let input = InputPanelView()
    private let downButton = UIButton(type: .custom)
    private var inputTop: NSLayoutConstraint!

    init(chatId: Int64, service: TelegramService, state: ChatScreenState) {
        self.chatId = chatId
        self.service = service
        self.state = state
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit {
        let service = service, chatId = chatId
        Task { @MainActor in
            service.closeHistory(chatId: chatId)
            VoicePlayer.shared.stop()
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        wallpaper.contentMode = .scaleToFill
        wallpaper.frame = view.bounds
        wallpaper.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        updateWallpaper()
        view.addSubview(wallpaper)

        table.transform = CGAffineTransform(scaleX: 1, y: -1)
        table.backgroundColor = .clear
        table.separatorStyle = .none
        table.dataSource = self
        table.delegate = self
        table.keyboardDismissMode = .interactive
        table.estimatedRowHeight = 0
        table.register(MessageCell.self, forCellReuseIdentifier: MessageCell.reuseId)
        table.register(ServiceCell.self, forCellReuseIdentifier: ServiceCell.reuseId)
        table.frame = view.bounds
        table.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        table.contentInsetAdjustmentBehavior = .never
        view.addSubview(table)
        // ContextGesture: через 0.12 с пузырь начинает сжиматься, через ещё 0.2 с — меню.
        let press = UILongPressGestureRecognizer(target: self, action: #selector(longPress(_:)))
        press.minimumPressDuration = 0.12
        // Короткие тапы по медиа и ссылкам не должны отменяться, пока меню не открылось.
        press.cancelsTouchesInView = false
        table.addGestureRecognizer(press)

        input.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(input)
        inputTop = input.topAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -47)
        NSLayoutConstraint.activate([
            input.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            input.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            input.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            inputTop,
        ])
        input.onHeightChange = { [weak self] in self?.updateInputHeight() }
        input.onSend = { [weak self] text in self?.send(text) }
        input.onCancelAccessory = { [weak self] in self?.setCompose(nil) }
        input.onAttach = { [weak self] in self?.pickMedia() }

        selectionPanel.isHidden = true
        view.addSubview(selectionPanel)
        selectionPanel.onDelete = { [weak self] in self?.deleteSelected() }
        selectionPanel.onForward = { [weak self] in self?.forwardSelected() }
        state.cancelSelection = { [weak self] in self?.setSelecting(false) }
        table.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(selectionTap(_:))).then { $0.cancelsTouchesInView = false })

        // Кнопка «вниз» — белый круг 38 со стрелкой, как в ChatHistoryNavigationButtons.
        downButton.backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? TG.rgb(0x1d1d1d) : .white }
        downButton.layer.cornerRadius = 19
        downButton.layer.shadowColor = UIColor.black.cgColor
        downButton.layer.shadowOpacity = 0.15
        downButton.layer.shadowRadius = 2
        downButton.layer.shadowOffset = CGSize(width: 0, height: 1)
        downButton.setImage(UIImage(systemName: "chevron.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)), for: .normal)
        downButton.tintColor = TG.rgb(0x858e99)
        downButton.alpha = 0
        downButton.addTarget(self, action: #selector(scrollToBottom), for: .touchUpInside)
        view.addSubview(downButton)

        NotificationCenter.default.addObserver(self, selector: #selector(videoNoteFinished(_:)), name: .videoNoteFinished, object: nil)
        history = service.openHistory(chatId: chatId)
        history.onChange = { [weak self] in self?.reload() }
        Task { await history.loadInitial() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateWallpaper()
        updateInputHeight()
        // В перевёрнутой таблице верхний inset — это нижний край экрана.
        let bottom = view.bounds.height - input.frame.minY
        selectionPanel.frame = input.frame
        let top = (view.window?.safeAreaInsets.top ?? view.safeAreaInsets.top) + 44 + state.actionBarHeight
        if table.contentInset.top != bottom + 4 || table.contentInset.bottom != top + 4 {
            table.contentInset = UIEdgeInsets(top: bottom + 4, left: 0, bottom: top + 4, right: 0)
            table.verticalScrollIndicatorInsets = UIEdgeInsets(top: bottom, left: 0, bottom: top, right: table.bounds.width - 8)
        }
        downButton.frame = CGRect(x: view.bounds.width - 38 - 6, y: input.frame.minY - 38 - 10, width: 38, height: 38)
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        updateWallpaper()
        if previous?.userInterfaceStyle != traitCollection.userInterfaceStyle { table.reloadData() }
    }

    private var wallpaperKey: (CGSize, Bool)?

    /// Сначала градиент (или чёрный в тёмной), потом — с узором, когда он загружен и отрисован.
    private func updateWallpaper() {
        let dark = traitCollection.userInterfaceStyle == .dark
        let size = view.bounds.size
        if let key = wallpaperKey, key.0 == size, key.1 == dark { return }
        wallpaperKey = (size, dark)
        if let ready = WallpaperRenderer.cached(size: size, dark: dark) {
            wallpaper.image = ready
            return
        }
        wallpaper.image = dark ? ChatWallpaper.darkImage : ChatWallpaper.image
        WallpaperRenderer.render(size: size, dark: dark) { [weak self] image in
            guard let self, let key = self.wallpaperKey, key.0 == size, key.1 == dark else { return }
            UIView.transition(with: self.wallpaper, duration: 0.25, options: .transitionCrossDissolve) {
                self.wallpaper.image = image
            }
        }
    }

    private func updateInputHeight() {
        let h = input.contentHeight
        if inputTop.constant != -h {
            inputTop.constant = -h
            view.layoutIfNeeded()
        }
    }

    // MARK: Отправка

    private func send(_ text: String) {
        switch compose {
        case .edit(let id):
            if let m = history.messages.first(where: { $0.id == id }), case .messageText = m.content {
                service.editText(chatId: chatId, messageId: id, text: text)
            } else {
                service.editCaption(chatId: chatId, messageId: id, text: text)
            }
        case .reply(let id):
            service.sendText(chatId: chatId, text: text, replyTo: id)
        case nil:
            service.sendText(chatId: chatId, text: text, replyTo: nil)
        }
        setCompose(nil)
        scrollToBottom()
    }

    private func setCompose(_ c: Compose?) {
        compose = c
        switch c {
        case .reply(let id):
            guard let m = history.messages.first(where: { $0.id == id }) else { return }
            input.setAccessory(icon: "arrowshape.turn.up.left", title: "Ответ \(senderInfo(m, store: service.chats).0)", text: MessagePreview.text(m))
            input.textView.becomeFirstResponder()
        case .edit(let id):
            guard let m = history.messages.first(where: { $0.id == id }) else { return }
            input.setAccessory(icon: "pencil", title: "Редактирование", text: MessagePreview.text(m))
            input.setText(Self.editableText(m) ?? "")
            input.textView.becomeFirstResponder()
        case nil:
            input.setAccessory(icon: nil, title: nil, text: nil)
        }
        updateInputHeight()
    }

    @objc private func scrollToBottom() {
        guard !rows.isEmpty else { return }
        table.setContentOffset(CGPoint(x: 0, y: -table.adjustedContentInset.top), animated: true)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        for case let cell as MessageCell in table.visibleCells { cell.updateBubbleGradient() }
        let away = scrollView.contentOffset.y + scrollView.adjustedContentInset.top > 300
        if (downButton.alpha > 0.5) != away {
            UIView.animate(withDuration: 0.2) { self.downButton.alpha = away ? 1 : 0 }
        }
    }

    // MARK: Данные

    /// Кружочек, который сейчас играет со звуком (раскрыт до min(404, ширина − 20)).
    private var playingNoteId: Int64?

    private func toggleVideoNote(_ id: Int64?) {
        let target = playingNoteId == id ? nil : id
        guard target != playingNoteId else { return }
        if let target, FileCenter.shared.path(videoNoteFile(target)) == nil {
            FileCenter.shared.request(videoNoteFile(target), priority: 32)
            return
        }
        playingNoteId = target
        rows = buildRows()
        UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0) {
            self.table.performBatchUpdates {
                for cell in self.table.visibleCells {
                    guard let ip = self.table.indexPath(for: cell), ip.row < self.rows.count,
                          case .message(let model, let spacing) = self.rows[ip.row],
                          let c = cell as? MessageCell else { continue }
                    c.configure(model, layout: self.layout(model, spacing: spacing), revealSpoilers: self.revealedSpoilers.contains(model.id))
                }
            }
        }
    }

    private func videoNoteFile(_ id: Int64) -> FileRef? {
        guard let m = history.messages.first(where: { $0.id == id }), case .messageVideoNote(let v) = m.content else { return nil }
        return FileRef(v.videoNote.video)
    }

    @objc private func videoNoteFinished(_ note: Foundation.Notification) {
        guard let id = note.userInfo?["id"] as? Int64, id == playingNoteId else { return }
        toggleVideoNote(nil)
    }

    private func reload() {
        rows = buildRows()
        table.reloadData()
        markVisibleRead()
    }

    private func markVisibleRead() {
        let ids = history.messages.prefix(50).filter { !$0.isOutgoing }.map(\.id)
        service.markRead(chatId: chatId, ids: ids)
    }

    private func date(_ m: Message) -> Foundation.Date { Foundation.Date(timeIntervalSince1970: TimeInterval(m.date)) }

    private func sender(_ m: Message) -> Int64 {
        switch m.senderId {
        case .messageSenderUser(let u): return u.userId
        case .messageSenderChat(let c): return c.chatId
        }
    }

    private func buildRows() -> [Row] {
        let store = service.chats
        let chat = store.chats[chatId]
        let isGroup = chat?.isGroup ?? false
        let isSaved = chat?.privateUserId != nil && chat?.privateUserId == service.me?.id
        let readOutbox = chat?.lastReadOutboxMessageId ?? 0
        let cal = Calendar.current

        // Альбом — несколько сообщений с одним mediaAlbumId — показываем одной строкой.
        var groups: [[Message]] = []
        for m in history.messages {
            if m.mediaAlbumId.rawValue != 0, let last = groups.last?.first, last.mediaAlbumId == m.mediaAlbumId {
                groups[groups.count - 1].append(m)
            } else {
                groups.append([m])
            }
        }

        func merges(_ a: Message, _ b: Message) -> Bool {
            !MessagePreview.isService(a) && !MessagePreview.isService(b)
                && sender(a) == sender(b) && a.isOutgoing == b.isOutgoing
                && abs(a.date - b.date) < 600
                && cal.isDate(date(a), inSameDayAs: date(b))
                && (a.forwardInfo == nil) == (b.forwardInfo == nil)
        }

        var result: [Row] = []
        for (gi, group) in groups.enumerated() {
            let m = group[0]   // самое новое в группе: его время и статус
            let oldest = group[group.count - 1]
            let newer = gi > 0 ? groups[gi - 1].last : nil
            let older = gi + 1 < groups.count ? groups[gi + 1].first : nil

            if MessagePreview.isService(m) {
                result.append(.service(serviceText(m, store: store)))
            } else {
                let withOlder = older.map { merges(oldest, $0) } ?? false
                let withNewer = newer.map { merges(m, $0) } ?? false
                let neighbors: BubbleNeighbors = switch (withOlder, withNewer) {
                case (false, false): .none
                case (true, true): .both
                case (true, false): .bottom
                case (false, true): .top
                }

                var text: RichText?
                var media: MessageModel.Media?
                if group.count > 1 {
                    var items: [MessageModel.MediaItem] = []
                    for part in group.reversed() {
                        let (caption, partMedia) = MessageMapper.content(part)
                        if let caption, text == nil { text = caption }
                        switch partMedia {
                        case .photo(let i), .video(let i): items.append(i)
                        default: break
                        }
                    }
                    media = items.isEmpty ? nil : .album(items)
                } else {
                    (text, media) = MessageMapper.content(m)
                }

                var status: MessageModel.Status = .none
                if m.isOutgoing && !isSaved {
                    if case .messageSendingStatePending = m.sendingState { status = .pending }
                    else if case .messageSendingStateFailed = m.sendingState { status = .failed }
                    else { status = m.id <= readOutbox ? .read : .sent }
                }

                var senderName: String?
                var senderColor: UInt32 = 0
                var senderStatus: Int64?
                var avatar: MessageModel.AvatarInfo?
                if isGroup && !m.isOutgoing {
                    let (name, color, path) = senderInfo(m, store: store)
                    if !withOlder {
                        senderName = name
                        senderColor = BubbleMetrics.nameColors[abs(color) % BubbleMetrics.nameColors.count]
                        if case .messageSenderUser(let u) = m.senderId { senderStatus = EmojiStatusInfo.customEmojiId(store.users[u.userId]) }
                    }
                    if !withNewer { avatar = .init(title: name, colorIndex: color, path: path) }
                }

                var model = MessageModel(
                    id: m.id,
                    incoming: !m.isOutgoing,
                    text: text,
                    media: media,
                    reply: reply(for: oldest, isGroup: isGroup, store: store),
                    forwardFrom: MessageMapper.forwardName(oldest, store: store),
                    time: Self.time.string(from: date(m)),
                    status: status,
                    neighbors: neighbors,
                    senderName: senderName,
                    senderColor: senderColor,
                    senderEmojiStatus: senderStatus,
                    avatar: avatar,
                    reservesAvatarSpace: isGroup && !m.isOutgoing,
                    isEdited: m.editDate > 0,
                    bigEmojiCount: media == nil && oldest.replyTo == nil && oldest.forwardInfo == nil && (m.interactionInfo?.reactions?.reactions.isEmpty ?? true) ? text?.emojiOnlyCount : nil,
                    reactions: (m.interactionInfo?.reactions?.reactions ?? []).compactMap { r in
                        // Пока поставивших ≤ 3 — вместо числа их аватарки, как в Telegram.
                        let avatars: [MessageModel.AvatarInfo] = r.totalCount <= 3 && r.recentSenderIds.count == r.totalCount
                            ? r.recentSenderIds.map { s in let (n, c, p) = self.senderInfo(s, store: store); return .init(title: n, colorIndex: c, path: p) } : []
                        switch r.type {
                        case .reactionTypeEmoji(let e): return .init(emoji: e.emoji, customEmojiId: nil, count: r.totalCount, isChosen: r.isChosen, avatars: avatars)
                        case .reactionTypeCustomEmoji(let c): return .init(emoji: nil, customEmojiId: c.customEmojiId.rawValue, count: r.totalCount, isChosen: r.isChosen, avatars: avatars)
                        case .reactionTypePaid: return .init(emoji: "⭐️", customEmojiId: nil, count: r.totalCount, isChosen: r.isChosen, avatars: [])
                        }
                    }
                )
                model.isPlayingNote = m.id == playingNoteId
                result.append(.message(model, spacing: withOlder ? BubbleMetrics.mergedSpacing : BubbleMetrics.groupSpacing))
            }

            if older == nil || !cal.isDate(date(oldest), inSameDayAs: date(older!)) {
                result.append(.date(Self.dayTitle(date(oldest))))
            }
        }
        return result
    }

    private func reply(for m: Message, isGroup: Bool, store: ChatStore) -> MessageModel.Reply? {
        guard case .messageReplyToMessage(let r)? = m.replyTo else { return nil }
        if let target = replied[m.id] ?? history.messages.first(where: { $0.id == r.messageId && r.chatId == chatId }) {
            let (name, color, _) = senderInfo(target, store: store)
            var thumb: FileRef?
            if case .messagePhoto(let p) = target.content, let s = p.photo.sizes.first { thumb = FileRef(s.photo) }
            if case .messageVideo(let v) = target.content, let t = v.video.thumbnail { thumb = FileRef(t.file) }
            return MessageModel.Reply(
                messageId: target.id,
                name: target.isOutgoing ? "Вы" : name,
                text: MessagePreview.text(target),
                color: isGroup && !target.isOutgoing ? BubbleMetrics.nameColors[abs(color) % BubbleMetrics.nameColors.count] : 0,
                thumb: thumb
            )
        }
        if !requestedReplies.contains(m.id) {
            requestedReplies.insert(m.id)
            let id = m.id
            Task {
                if let target = await service.repliedMessage(chatId: chatId, messageId: id) {
                    replied[id] = target
                    reload()
                }
            }
        }
        return MessageModel.Reply(messageId: r.messageId, name: "…", text: " ", color: 0, thumb: nil)
    }

    private func senderInfo(_ m: Message, store: ChatStore) -> (String, Int, String?) {
        senderInfo(m.senderId, store: store)
    }

    private func senderInfo(_ sender: MessageSender, store: ChatStore) -> (String, Int, String?) {
        switch sender {
        case .messageSenderUser(let u):
            guard let user = store.users[u.userId] else { return ("", Int(u.userId), nil) }
            let name = [user.firstName, user.lastName].filter { !$0.isEmpty }.joined(separator: " ")
            return (name, user.accentColorId, store.path(for: user.profilePhoto?.small))
        case .messageSenderChat(let c):
            let chat = store.chats[c.chatId]
            return (chat?.title ?? "", chat?.accentColorId ?? 0, store.path(for: chat?.photo))
        }
    }

    private func serviceText(_ m: Message, store: ChatStore) -> String {
        let name: String = {
            if case .messageSenderUser(let u) = m.senderId, let user = store.users[u.userId] { return user.firstName }
            return ""
        }()
        let text = MessagePreview.text(m)
        return name.isEmpty ? text : "\(name): \(text.prefix(1).lowercased() + text.dropFirst())"
    }

    private static let time: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private static func dayTitle(_ d: Foundation.Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "Сегодня" }
        if cal.isDateInYesterday(d) { return "Вчера" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = cal.isDate(d, equalTo: Foundation.Date(), toGranularity: .year) ? "d MMMM" : "d MMMM yyyy"
        return f.string(from: d)
    }

    private func layout(_ m: MessageModel, spacing: CGFloat) -> MessageLayout {
        let width = table.bounds.width
        if let c = layoutCache[m.id], c.0 == width, c.1 == m, c.2 == spacing { return c.3 }
        let l = MessageLayout.make(m, width: width, topSpacing: spacing)
        layoutCache[m.id] = (width, m, spacing, l)
        return l
    }

    // MARK: Таблица

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        switch rows[indexPath.row] {
        case .message(let m, let spacing): return layout(m, spacing: spacing).height
        case .date: return ServiceCell.height
        case .service(let text): return ServiceCell.height(text: text, width: tableView.bounds.width)
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch rows[indexPath.row] {
        case .message(let m, let spacing):
            let cell = tableView.dequeueReusableCell(withIdentifier: MessageCell.reuseId, for: indexPath) as! MessageCell
            cell.delegate = self
            cell.configure(m, layout: layout(m, spacing: spacing), revealSpoilers: revealedSpoilers.contains(m.id))
            cell.setSelection(state.isSelecting ? selected.contains(m.id) : nil, incoming: m.incoming)
            return cell
        case .date(let text), .service(let text):
            let cell = tableView.dequeueReusableCell(withIdentifier: ServiceCell.reuseId, for: indexPath) as! ServiceCell
            cell.configure(text: text, width: tableView.bounds.width, height: self.tableView(tableView, heightForRowAt: indexPath))
            return cell
        }
    }

    func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        if indexPath.row >= rows.count - 15 { Task { await history.loadOlder() } }
    }

    // MARK: Меню по долгому нажатию

    /// Нажатие в процессе: ячейка, сообщение, старт сжатия и подгружаемые данные для меню.
    private struct PressState {
        let cell: MessageCell
        let model: MessageModel
        let message: Message
        let start: CFTimeInterval
        let minScale: CGFloat
        let startPoint: CGPoint
        let prefetch: Task<MenuData, Never>
    }

    private struct MenuData {
        var reactions: [(String?, Int64?)] = []
        var properties: MessageProperties?
        var readDate: Int?
    }

    private var press: PressState?
    private var pressLink: CADisplayLink?
    private static let pressDuration: CFTimeInterval = 0.2

    @objc private func longPress(_ g: UILongPressGestureRecognizer) {
        switch g.state {
        case .began:
            guard !state.isSelecting else { return }
            let point = g.location(in: table)
            guard let indexPath = table.indexPathForRow(at: point),
                  case .message(let model, _) = rows[indexPath.row],
                  let cell = table.cellForRow(at: indexPath) as? MessageCell,
                  let m = history.messages.first(where: { $0.id == model.id }) else { return }
            let side = cell.messageRect.width
            let service = service, chatId = chatId
            let canRead = m.isOutgoing && service.chats.chats[chatId]?.privateUserId != nil && model.status == .read
            let prefetch = Task { @MainActor in
                async let reactions = service.availableReactions(chatId: chatId, messageId: m.id)
                async let properties = service.messageProperties(chatId: chatId, messageId: m.id)
                async let readDate: Int? = canRead ? service.readDate(chatId: chatId, messageId: m.id) : nil
                let data = await MenuData(reactions: reactions, properties: properties, readDate: readDate)
                ReactionAssets.shared.prefetch(data.reactions.compactMap(\.0))
                return data
            }
            press = PressState(cell: cell, model: model, message: m, start: CACurrentMediaTime(),
                               minScale: max(0.7, (side - 15) / max(side, 1)), startPoint: g.location(in: view), prefetch: prefetch)
            let link = CADisplayLink(target: self, selector: #selector(pressTick))
            link.add(to: .main, forMode: .common)
            pressLink = link
        case .changed:
            guard let p = press else { return }
            let now = g.location(in: view)
            if hypot(now.x - p.startPoint.x, now.y - p.startPoint.y) > 10 { cancelPress(animated: true) }
        case .ended, .cancelled, .failed:
            cancelPress(animated: true)
        default:
            break
        }
    }

    @objc private func pressTick() {
        guard let p = press else { return }
        let t = min(1, (CACurrentMediaTime() - p.start) / Self.pressDuration)
        applyPressScale(p, scale: 1 - (1 - p.minScale) * CGFloat(t))
        guard t >= 1 else { return }
        pressLink?.invalidate()
        pressLink = nil
        press = nil
        view.endEditing(true)
        // Как cancelOtherGestures: тап, начатый тем же пальцем, уже не сработает.
        Self.cancelGestures(in: p.cell)
        Task {
            let data = await p.prefetch.value
            presentMenu(for: p.message, model: p.model, cell: p.cell, scale: p.minScale, data: data)
        }
    }

    /// Масштаб вокруг центра пузыря через sublayerTransform, как ContextControllerSourceNode.
    private func applyPressScale(_ p: PressState, scale: CGFloat) {
        let content = p.cell.contentView
        let rect = p.cell.messageRect
        let dx = rect.midX - content.bounds.midX, dy = rect.midY - content.bounds.midY
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        content.layer.sublayerTransform = CATransform3DTranslate(CATransform3DScale(CATransform3DMakeTranslation(dx, dy, 0), scale, scale, 1), -dx, -dy, 0)
        CATransaction.commit()
    }

    private static func cancelGestures(in view: UIView) {
        for g in view.gestureRecognizers ?? [] where g.isEnabled {
            g.isEnabled = false
            g.isEnabled = true
        }
        view.subviews.forEach { cancelGestures(in: $0) }
    }

    private func cancelPress(animated: Bool) {
        guard let p = press else { return }
        pressLink?.invalidate()
        pressLink = nil
        press = nil
        p.prefetch.cancel()
        let layer = p.cell.contentView.layer
        let from = layer.presentation()?.sublayerTransform ?? layer.sublayerTransform
        layer.sublayerTransform = CATransform3DIdentity
        if animated {
            let anim = CABasicAnimation(keyPath: "sublayerTransform")
            anim.fromValue = NSValue(caTransform3D: from)
            anim.toValue = NSValue(caTransform3D: CATransform3DIdentity)
            anim.duration = 0.2
            anim.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(anim, forKey: "pressReset")
        }
    }

    private func presentMenu(for m: Message, model: MessageModel, cell: MessageCell, scale: CGFloat, data: MenuData) {
        let chosen = Set(model.reactions.filter(\.isChosen).map { $0.emoji ?? "\($0.customEmojiId ?? 0)" })
        let options: [MessageContextMenu.Reaction] = data.reactions.map {
            MessageContextMenu.Reaction(emoji: $0.0, customEmojiId: $0.1, isChosen: chosen.contains($0.0 ?? "\($0.1 ?? 0)"))
        }

        // Снимок без сжатия; сжатие передаём в меню, оно его и распрямляет.
        cell.contentView.layer.sublayerTransform = CATransform3DIdentity
        let rect = cell.messageRect.insetBy(dx: -2, dy: -2)
        guard let full = cell.contentView.snapshotView(afterScreenUpdates: true) else { return }
        let clip = UIView(frame: CGRect(origin: .zero, size: rect.size))
        clip.clipsToBounds = true
        full.frame.origin = CGPoint(x: -rect.minX, y: -rect.minY)
        clip.addSubview(full)
        let source = cell.contentView.convert(rect, to: view.window)

        var infos: [MessageContextMenu.Info] = []
        if let read = data.readDate { infos.append(.init(icon: "CtxReadInfo", text: Self.menuDate("прочитано", read))) }
        if m.editDate > 0 { infos.append(.init(icon: "CtxEditedInfo", text: Self.menuDate("изменено", m.editDate))) }

        let menu = MessageContextMenu(
            snapshot: clip, sourceFrame: source, alignRight: !model.incoming, initialScale: scale,
            infos: infos,
            actions: menuActions(m, model: model, properties: data.properties),
            reactions: options,
            onReaction: { [weak self] r in
                guard let self else { return }
                service.toggleReaction(chatId: chatId, messageId: m.id, emoji: r.emoji, customEmojiId: r.customEmojiId, remove: r.isChosen)
                if !r.isChosen, let e = r.emoji { playReactionEffect(messageId: m.id, emoji: e) }
            }
        )
        cell.contentView.alpha = 0
        present(menu, animated: false)
        menu.onDismiss = { cell.contentView.alpha = 1 }
    }

    /// Текст сообщения или подпись к медиа — то, что меняет «Изменить».
    static func editableText(_ m: Message) -> String? {
        switch m.content {
        case .messageText(let t): return t.text.text
        case .messagePhoto(let p): return p.caption.text
        case .messageVideo(let v): return v.caption.text
        case .messageAnimation(let a): return a.caption.text
        case .messageDocument(let d): return d.caption.text
        case .messageAudio(let a): return a.caption.text
        case .messageVoiceNote(let v): return v.caption.text
        default: return nil
        }
    }

    /// «прочитано сегодня в 13:05», «изменено вчера в 21:10», «прочитано 12.11.26 в 09:00».
    static func menuDate(_ prefix: String, _ timestamp: Int) -> String {
        let d = Foundation.Date(timeIntervalSince1970: TimeInterval(timestamp))
        let cal = Calendar.current
        let time = DateFormatter()
        time.dateFormat = "HH:mm"
        if cal.isDateInToday(d) { return "\(prefix) сегодня в \(time.string(from: d))" }
        if cal.isDateInYesterday(d) { return "\(prefix) вчера в \(time.string(from: d))" }
        let date = DateFormatter()
        date.dateFormat = "dd.MM.yy"
        return "\(prefix) \(date.string(from: d)) в \(time.string(from: d))"
    }

    /// effectAnimation поверх плашки, когда она появится (после ответа TDLib и перерисовки).
    private func playReactionEffect(messageId: Int64, emoji: String, attempt: Int = 0) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self else { return }
            let cell = table.visibleCells.compactMap { $0 as? MessageCell }.first { $0.messageId == messageId }
            guard let frame = cell?.reactionIconFrame(emoji: emoji, customEmojiId: nil, in: view) else {
                if attempt < 10 { playReactionEffect(messageId: messageId, emoji: emoji, attempt: attempt + 1) }
                return
            }
            guard let a = ReactionAssets.shared.animation(emoji, .effect) else { return }
            let size = frame.width * 5
            let v = LottieAnimationView(animation: a)
            v.isUserInteractionEnabled = false
            v.contentMode = .scaleAspectFit
            v.frame = CGRect(x: frame.midX - size / 2, y: frame.midY - size / 2, width: size, height: size)
            view.addSubview(v)
            v.play { _ in v.removeFromSuperview() }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    /// Порядок как в ChatInterfaceStateContextMenus: ответить, скопировать, перевести, закрепить, переслать, удалить | выбрать.
    private func menuActions(_ m: Message, model: MessageModel, properties: MessageProperties?) -> [MessageContextMenu.Action] {
        var actions: [MessageContextMenu.Action] = [
            .init(title: "Ответить", icon: "CtxReply") { [weak self] in self?.setCompose(.reply(m.id)) },
        ]
        let text: String? = {
            if case .messageText(let t) = m.content { return t.text.text }
            return model.text?.text
        }()
        if let text, !text.isEmpty {
            actions.append(.init(title: "Скопировать", icon: "CtxCopy") { UIPasteboard.general.string = text })
            actions.append(.init(title: "Перевести", icon: "CtxTranslate") { [weak self] in
                self?.state.translation = TranslationRequest(original: text)
            })
        }
        // Как canEditMessage: текст и подписи к медиа, пока TDLib разрешает (48 ч, свои сообщения).
        if properties?.canBeEdited ?? (m.isOutgoing && { if case .messageText = m.content { return true }; return false }()) {
            actions.append(.init(title: "Изменить", icon: "CtxEdit") { [weak self] in self?.setCompose(.edit(m.id)) })
        }
        let chatId = chatId
        if m.isPinned {
            actions.append(.init(title: "Открепить", icon: "CtxUnpin") { [weak self] in self?.service.setPinned(chatId: chatId, messageId: m.id, pinned: false) })
        } else {
            actions.append(.init(title: "Закрепить", icon: "CtxPin") { [weak self] in self?.service.setPinned(chatId: chatId, messageId: m.id, pinned: true) })
        }
        if case .messagePhoto = m.content, let path = photoPath(m) {
            actions.append(.init(title: "Сохранить в Фото", icon: "CtxDownload") {
                if let image = UIImage(contentsOfFile: path) { UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil) }
            })
        }
        let ids = albumIds(for: m)
        actions.append(.init(title: "Переслать", icon: "CtxForward") { [weak self] in
            self?.state.forwardRequest = ForwardRequest(fromChatId: chatId, messageIds: ids)
        })
        actions.append(.init(title: "Удалить", icon: "CtxDelete", destructive: true) { [weak self] in self?.confirmDelete(m) })
        actions.append(.init(title: "Выбрать", icon: "CtxSelect", sectionBreak: true) { [weak self] in
            self?.setSelecting(true)
            self?.toggleSelected(ids)
        })
        return actions
    }

    // MARK: Выбор сообщений

    private func setSelecting(_ on: Bool) {
        state.isSelecting = on
        if !on { selected.removeAll() }
        state.selectedCount = selected.count
        input.isHidden = on
        selectionPanel.isHidden = !on
        view.endEditing(true)
        UIView.animate(withDuration: 0.2) { self.table.reloadData() }
    }

    private func toggleSelected(_ ids: [Int64]) {
        if ids.allSatisfy(selected.contains) { ids.forEach { selected.remove($0) } } else { ids.forEach { selected.insert($0) } }
        state.selectedCount = selected.count
        selectionPanel.setEnabled(!selected.isEmpty)
        table.reloadData()
    }

    @objc private func selectionTap(_ g: UITapGestureRecognizer) {
        guard state.isSelecting, let indexPath = table.indexPathForRow(at: g.location(in: table)),
              case .message(let model, _) = rows[indexPath.row],
              let m = history.messages.first(where: { $0.id == model.id }) else { return }
        toggleSelected(albumIds(for: m))
    }

    private func deleteSelected() {
        let ids = Array(selected)
        guard !ids.isEmpty else { return }
        let allOutgoing = ids.allSatisfy { id in history.messages.first { $0.id == id }?.isOutgoing ?? false }
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        if allOutgoing || service.chats.chats[chatId]?.privateUserId != nil {
            sheet.addAction(UIAlertAction(title: "Удалить у всех", style: .destructive) { [weak self] _ in
                guard let self else { return }
                service.deleteMessages(chatId: chatId, ids: ids, revoke: true)
                setSelecting(false)
            })
        }
        sheet.addAction(UIAlertAction(title: "Удалить у меня", style: .destructive) { [weak self] _ in
            guard let self else { return }
            service.deleteMessages(chatId: chatId, ids: ids, revoke: false)
            setSelecting(false)
        })
        sheet.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        present(sheet, animated: true)
    }

    private func forwardSelected() {
        let ids = history.messages.map(\.id).filter(selected.contains).sorted()
        guard !ids.isEmpty else { return }
        state.forwardRequest = ForwardRequest(fromChatId: chatId, messageIds: ids)
        setSelecting(false)
    }

    /// Как в Telegram: «Удалить у меня» / «Удалить у меня и у <имя>».
    private func confirmDelete(_ m: Message) {
        let ids = albumIds(for: m)
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        let chat = service.chats.chats[chatId]
        if m.isOutgoing || chat?.privateUserId != nil {
            let other = chat?.privateUserId != nil ? " и у \(chat?.title ?? "")" : " у всех"
            sheet.addAction(UIAlertAction(title: chat?.privateUserId != nil ? "Удалить у меня\(other)" : "Удалить\(other)", style: .destructive) { [weak self] _ in
                guard let self else { return }
                self.service.deleteMessages(chatId: self.chatId, ids: ids, revoke: true)
            })
        }
        sheet.addAction(UIAlertAction(title: "Удалить у меня", style: .destructive) { [weak self] _ in
            guard let self else { return }
            self.service.deleteMessages(chatId: self.chatId, ids: ids, revoke: false)
        })
        sheet.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        present(sheet, animated: true)
    }

    private func albumIds(for m: Message) -> [Int64] {
        guard m.mediaAlbumId.rawValue != 0 else { return [m.id] }
        return history.messages.filter { $0.mediaAlbumId == m.mediaAlbumId }.map(\.id)
    }

    private func photoPath(_ m: Message) -> String? {
        guard case .messagePhoto(let p) = m.content, let s = MessageMapper.bestSize(p.photo.sizes, target: 4000) else { return nil }
        return FileCenter.shared.path(FileRef(s.photo))
    }

    // MARK: MessageCellDelegate

    func openMedia(messageId: Int64, item: MessageModel.MediaItem, from view: UIView) {
        if let m = history.messages.first(where: { $0.id == messageId }), case .messageVideoNote = m.content {
            toggleVideoNote(messageId)
            return
        }
        // Все фото и видео загруженной истории — от старых к новым, чтобы листать.
        var entries: [MediaViewerController.Entry] = []
        var start = 0
        let store = service.chats
        for m in history.messages.reversed() {
            let (_, media) = MessageMapper.content(m)
            let one: MessageModel.MediaItem?
            switch media {
            case .photo(let i), .video(let i): one = i
            case .gif(let i): one = i
            default: one = nil
            }
            guard let i = one else { continue }
            if i.messageId == item.messageId && i.full == item.full { start = entries.count }
            let name = m.isOutgoing ? "Вы" : senderInfo(m, store: store).0
            let f = DateFormatter()
            f.locale = Locale(identifier: "ru_RU")
            f.dateFormat = "d MMMM, HH:mm"
            entries.append(.init(item: i, title: name.isEmpty ? (store.chats[chatId]?.title ?? "") : name, date: f.string(from: date(m))))
        }
        if entries.isEmpty { entries = [.init(item: item, title: "", date: "")] }
        present(MediaViewerController(entries: entries, index: start), animated: true)
    }

    func openFile(_ file: MessageModel.FileItem, messageId: Int64) {
        if let path = FileCenter.shared.path(file.file) {
            if file.isMusic {
                VoicePlayer.shared.toggle(fileId: file.file.id, path: path, isOgg: false)
                return
            }
            let preview = FilePreview(path: path, name: file.name)
            filePreview = preview
            let ql = QLPreviewController()
            ql.dataSource = preview
            present(ql, animated: true)
        } else if FileCenter.shared.isDownloading(file.file) {
            FileCenter.shared.cancel(file.file)
        } else {
            FileCenter.shared.request(file.file, priority: 32)
        }
    }

    func openLink(_ url: URL) {
        if url.scheme == "http" || url.scheme == "https" {
            present(SFSafariViewController(url: url), animated: true)
        } else {
            UIApplication.shared.open(url)
        }
    }

    func openReply(messageId: Int64) {
        guard let index = rows.firstIndex(where: { if case .message(let m, _) = $0 { return m.id == messageId }; return false }) else { return }
        table.scrollToRow(at: IndexPath(row: index, section: 0), at: .middle, animated: true)
    }

    func toggleReaction(messageId: Int64, chip: MessageModel.ReactionChip) {
        service.toggleReaction(chatId: chatId, messageId: messageId, emoji: chip.emoji, customEmojiId: chip.customEmojiId, remove: chip.isChosen)
    }

    func revealSpoiler(messageId: Int64) {
        revealedSpoilers.insert(messageId)
        table.reloadData()
    }

    // MARK: Вложения

    private func pickMedia() {
        let picker = MediaPicker { [weak self] urls in
            guard let self else { return }
            for (url, isVideo) in urls {
                self.service.sendMedia(chatId: self.chatId, path: url.path, isVideo: isVideo, replyTo: self.replyId)
            }
            self.setCompose(nil)
        }
        picker.present(from: self)
    }

    private var replyId: Int64? {
        if case .reply(let id) = compose { return id }
        return nil
    }
}

struct ChatControllerView: UIViewControllerRepresentable {
    let chatId: Int64
    let service: TelegramService
    let state: ChatScreenState
    /// Меняется вместе с высотой плашки — пересчитываем отступы.
    let topExtra: CGFloat

    func makeUIViewController(context: Context) -> ChatViewController {
        ChatViewController(chatId: chatId, service: service, state: state)
    }

    func updateUIViewController(_ controller: ChatViewController, context: Context) {
        controller.view.setNeedsLayout()
    }
}

extension NSObjectProtocol {
    func then(_ f: (Self) -> Void) -> Self { f(self); return self }
}
