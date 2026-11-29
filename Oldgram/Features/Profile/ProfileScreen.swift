import Combine
import SwiftUI
import TDLibKit

/// Профиль собеседника или группы — PeerInfoScreen из release-12.0 (без фото на всю шапку).
/// Шапка: аватар 100 на 22 ниже статус-бара, имя Medium 28 на 9 ниже, статус Regular 17 на 1 ниже,
/// кнопки 58pt с промежутком 8 и отступом 16 по краям, скругление 11, подпись Regular 11 строчными;
/// высота шапки = 44 + 135 + 99, кнопки на 16 выше её низа. Дальше — карточка сведений и вкладки медиа.
struct ProfileScreen: View {
    @Environment(TelegramService.self) private var telegram
    @Environment(Navigator.self) private var navigator
    let chatId: Int64

    @State private var info = TelegramService.ProfileInfo()
    @State private var headerOffset: CGFloat = 0
    @State private var subtitleText: String?
    @State private var now = Foundation.Date()

    private var collapsed: Bool { headerOffset < -150 }

    var body: some View {
        let chat = telegram.chats.chats[chatId]
        ZStack(alignment: .top) {
            ScrollView {
                VStack(spacing: 0) {
                    header(chat)
                        .background(GeometryReader { g in
                            Color.clear.preference(key: ProfileOffsetKey.self, value: g.frame(in: .named("profile")).minY)
                        })
                    infoCard
                        .padding(.bottom, 24)
                    ProfileMediaPanes(chatId: chatId)
                }
            }
            .coordinateSpace(name: "profile")
            .onPreferenceChange(ProfileOffsetKey.self) { headerOffset = $0 }
            .background(TG.blocksBackground)

            TGNavigationBar(title: collapsed ? (chat?.title ?? "") : "", subtitle: collapsed ? status(chat)?.0 : nil,
                            showsSeparator: collapsed, showsBackground: collapsed, leading: {
                NavBackButton()
            }, trailing: {
                if isContact { NavTextButton(title: "Изм.") {} }
            })
            .animation(.easeInOut(duration: 0.2), value: collapsed)
        }
        .task(id: chatId) {
            if let chat {
                info = await telegram.profileInfo(chat)
                if chat.privateUserId == nil { subtitleText = await telegram.chatSubtitle(chat) }
            }
        }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { now = $0 }
    }

    private var user: User? { telegram.chats.chats[chatId]?.privateUserId.flatMap { telegram.chats.users[$0] } }
    private var isContact: Bool { user?.isContact ?? false }

    private func status(_ chat: ChatItem?) -> (String, Bool)? {
        guard let chat else { return nil }
        if let uid = chat.privateUserId {
            if let u = telegram.chats.users[uid], case .userTypeBot = u.type { return ("бот", false) }
            return UserStatusText.presence(telegram.chats.statuses[uid] ?? telegram.chats.users[uid]?.status, now: now)
        }
        return subtitleText.map { ($0, false) }
    }

    // MARK: Шапка

    @ViewBuilder private func header(_ chat: ChatItem?) -> some View {
        VStack(spacing: 0) {
            if let chat {
                AvatarView(title: chat.title, colorIndex: chat.accentColorId, path: telegram.chats.path(for: chat.photo), diameter: 100)
            }
            HStack(spacing: 6) {
                Text(chat?.title ?? "")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(TG.primaryText)
                    .lineLimit(1)
                PeerBadge(user: user, size: 22)
            }
            .padding(.top, 9)
            .padding(.horizontal, 16)
            if let s = status(chat) {
                Text(s.0)
                    .font(.system(size: 17))
                    .foregroundStyle(s.1 ? TG.accent : TG.secondaryText)
                    .lineLimit(1)
                    .padding(.top, 1)
            }
            Spacer(minLength: 0)
            buttons(chat)
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
        }
        .padding(.top, 22)
        .frame(maxWidth: .infinity)
        .frame(height: 44 + 135 + 99)
    }

    private struct HeaderButton: Identifiable {
        let id: String
        let icon: String
        let title: String
        let action: () -> Void
    }

    /// peerInfoHeaderButtons: из чата у пользователя — звонок, видео (если можно), звук, поиск; у групп — звук, поиск, ещё.
    private func buttons(_ chat: ChatItem?) -> some View {
        var list: [HeaderButton] = []
        let muted = chat?.isMuted ?? false
        let isUser = chat?.privateUserId != nil
        let isBot: Bool = { if case .userTypeBot? = user?.type { return true }; return false }()
        if isUser && !isBot {
            list.append(.init(id: "call", icon: "PeerButtonCall", title: "звонок") {})
            if info.supportsVideo { list.append(.init(id: "video", icon: "PeerButtonVideo", title: "видео") {}) }
        }
        list.append(.init(id: "mute", icon: muted ? "PeerButtonUnmute" : "PeerButtonMute", title: muted ? "вкл. звук" : "выкл. звук") {
            telegram.setMuted(chatId: chatId, muted: !muted)
        })
        list.append(.init(id: "search", icon: "PeerButtonSearch", title: "поиск") { navigator.pop() })
        if !isUser { list.append(.init(id: "more", icon: "PeerButtonMore", title: "ещё") {}) }

        return HStack(spacing: 8) {
            ForEach(list) { b in
                Button(action: b.action) {
                    ZStack(alignment: .top) {
                        Image(b.icon)
                            .renderingMode(.template)
                            .foregroundStyle(TG.accent)
                            .frame(width: 40, height: 40)
                            .padding(.top, 1)
                        Text(b.title)
                            .font(.system(size: 11))
                            .foregroundStyle(TG.accent)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                            .padding(.bottom, 9)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 58)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(TG.itemBlocks))
                    .contentShape(Rectangle())
                }
                .buttonStyle(ProfileButtonStyle())
            }
        }
    }

    // MARK: Сведения

    private struct InfoRow: Identifiable {
        let id: String
        let label: String
        let value: String
        let accent: Bool
    }

    /// PeerInfoScreenLabeledValueItem: подпись Regular 14, значение Regular 17 (телефон и ссылки — акцентом).
    @ViewBuilder private var infoCard: some View {
        let rows: [InfoRow] = [
            info.phone.map { InfoRow(id: "phone", label: "мобильный", value: $0, accent: true) },
            info.username.map { InfoRow(id: "username", label: "имя пользователя", value: $0, accent: true) },
            info.link.map { InfoRow(id: "link", label: "ссылка", value: $0, accent: true) },
            info.about.map { InfoRow(id: "about", label: user == nil ? "описание" : "о себе", value: $0, accent: false) },
            info.birthday.map { InfoRow(id: "birthday", label: "день рождения", value: $0, accent: false) },
        ].compactMap { $0 }
        if !rows.isEmpty {
            SettingsSection {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row.label)
                            .font(.system(size: 14))
                            .foregroundStyle(TG.primaryText)
                        Text(row.value)
                            .font(.system(size: 17))
                            .foregroundStyle(row.accent ? TG.accent : TG.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .contextMenu { Button("Скопировать") { UIPasteboard.general.string = row.value } }
                    .overlay(alignment: .bottom) {
                        if index < rows.count - 1 { Hairline().padding(.leading, 16) }
                    }
                }
            }
        }
    }
}

private struct ProfileButtonStyle: SwiftUI.ButtonStyle {
    func makeBody(configuration: ButtonStyleConfiguration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
    }
}

private struct ProfileOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

// MARK: - Вкладки медиа

/// PeerInfoPaneContainerNode: вкладки Medium 14 с подчёркиванием, «Медиа» — сетка 3 в ряд с зазором 1,
/// остальное списком. Пустые вкладки не показываются.
struct ProfileMediaPanes: View {
    @Environment(TelegramService.self) private var telegram
    let chatId: Int64

    enum Pane: String, CaseIterable, Identifiable {
        case media = "Медиа", files = "Файлы", links = "Ссылки", voice = "Голосовые", gifs = "GIF"
        var id: String { rawValue }
        var filter: SearchMessagesFilter {
            switch self {
            case .media: .searchMessagesFilterPhotoAndVideo
            case .files: .searchMessagesFilterDocument
            case .links: .searchMessagesFilterUrl
            case .voice: .searchMessagesFilterVoiceAndVideoNote
            case .gifs: .searchMessagesFilterAnimation
            }
        }
    }

    @State private var content: [Pane: [Message]] = [:]
    @State private var selected: Pane = .media

    private var available: [Pane] { Pane.allCases.filter { !(content[$0] ?? []).isEmpty } }

    var body: some View {
        VStack(spacing: 0) {
            if !available.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 24) {
                        ForEach(available) { pane in
                            let isOn = pane == selected
                            Button { withAnimation(.easeInOut(duration: 0.25)) { selected = pane } } label: {
                                Text(pane.rawValue)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(isOn ? TG.accent : TG.secondaryText)
                                    .lineLimit(1)
                                    .fixedSize()
                                    .frame(height: 44)
                                    .overlay(alignment: .bottom) {
                                        if isOn {
                                            UnevenRoundedRectangle(topLeadingRadius: 1.5, topTrailingRadius: 1.5)
                                                .fill(TG.accent)
                                                .frame(height: 3)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .frame(maxWidth: .infinity)
                .background(TG.plainBackground)
                .overlay(alignment: .bottom) { Hairline() }

                pane(selected)
                    .frame(maxWidth: .infinity, minHeight: 300, alignment: .top)
                    .background(TG.plainBackground)
            }
        }
        .task(id: chatId) {
            for pane in Pane.allCases {
                let found = await telegram.searchMedia(chatId: chatId, filter: pane.filter)
                content[pane] = found
                if let first = available.first, (content[selected] ?? []).isEmpty { selected = first }
            }
        }
    }

    @ViewBuilder private func pane(_ pane: Pane) -> some View {
        let messages = content[pane] ?? []
        switch pane {
        case .media, .gifs:
            let columns = Array(repeating: GridItem(.flexible(), spacing: 1), count: 3)
            LazyVGrid(columns: columns, spacing: 1) {
                ForEach(messages, id: \.id) { m in
                    MediaThumb(message: m)
                        .aspectRatio(1, contentMode: .fill)
                        .clipped()
                }
            }
        default:
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(messages, id: \.id) { m in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Self.title(m))
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(pane == .links ? TG.accent : TG.primaryText)
                            .lineLimit(1)
                        Text(Self.subtitle(m))
                            .font(.system(size: 14))
                            .foregroundStyle(TG.secondaryText)
                            .lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .overlay(alignment: .bottom) { Hairline().padding(.leading, 16) }
                }
            }
        }
    }

    private static func title(_ m: Message) -> String {
        switch m.content {
        case .messageDocument(let d): return d.document.fileName
        case .messageVoiceNote: return "Голосовое сообщение"
        case .messageVideoNote: return "Видеосообщение"
        case .messageText(let t):
            if let e = t.text.entities.first(where: { if case .textEntityTypeUrl = $0.type { return true }; if case .textEntityTypeTextUrl = $0.type { return true }; return false }) {
                if case .textEntityTypeTextUrl(let u) = e.type { return u.url }
                let ns = t.text.text as NSString
                return ns.substring(with: NSRange(location: e.offset, length: e.length))
            }
            return t.text.text
        default: return MessagePreview.text(m)
        }
    }

    private static func subtitle(_ m: Message) -> String {
        let d = Foundation.Date(timeIntervalSince1970: TimeInterval(m.date))
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "d MMMM yyyy, HH:mm"
        if case .messageText(let t) = m.content { return t.text.text }
        return f.string(from: d)
    }
}

/// Превью фото/видео/GIF в сетке: миниатюра → уменьшенная копия по мере скачивания.
private struct MediaThumb: View {
    let message: Message
    @State private var image: UIImage?

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .bottomTrailing) {
                Color(uiColor: UIColor(white: 0.5, alpha: 0.15))
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: g.size.width, height: g.size.height)
                        .clipped()
                }
                if let d = duration {
                    Text(MessageModel.durationText(d))
                        .font(.system(size: 11))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.black.opacity(0.5)))
                        .padding(4)
                }
            }
        }
        .onAppear(perform: load)
        .onReceive(NotificationCenter.default.publisher(for: .fileUpdated)) { note in
            if let id = note.userInfo?["id"] as? Int, id == thumbFile?.id { load() }
        }
    }

    private var duration: Int? {
        if case .messageVideo(let v) = message.content { return v.video.duration }
        return nil
    }

    private var thumbFile: File? {
        switch message.content {
        case .messagePhoto(let p): return MessageMapper.bestSize(p.photo.sizes, target: 320)?.photo
        case .messageVideo(let v): return v.video.thumbnail?.file
        case .messageAnimation(let a): return a.animation.thumbnail?.file
        default: return nil
        }
    }

    private var mini: Data? {
        switch message.content {
        case .messagePhoto(let p): return p.photo.minithumbnail?.data
        case .messageVideo(let v): return v.video.minithumbnail?.data
        case .messageAnimation(let a): return a.animation.minithumbnail?.data
        default: return nil
        }
    }

    private func load() {
        if let file = thumbFile {
            let ref = FileRef(file)
            if let path = FileCenter.shared.path(ref), let img = UIImage(contentsOfFile: path) {
                image = img
                return
            }
            FileCenter.shared.request(ref, priority: 8)
        }
        if image == nil, let mini, let img = UIImage(data: mini) { image = img }
    }
}
