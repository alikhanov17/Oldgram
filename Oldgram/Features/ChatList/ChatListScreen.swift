import SwiftUI
import TDLibKit

/// Шапка как ChatListNavigationBar: статус-бар + 3, навбар 44, истории 83 (если есть), поиск 54, папки 40.
/// При прокрутке вверх сначала уезжают истории (в навбаре остаются мини-аватарки), потом поиск; папки остаются.
struct ChatListScreen: View {
    @Environment(TelegramService.self) private var telegram
    @Environment(Navigator.self) private var navigator
    @State private var scrollOffset: CGFloat = 0

    static let storiesHeight: CGFloat = 83
    static let searchHeight: CGFloat = 54
    static let tabsHeight: CGFloat = 40

    var body: some View {
        let store = telegram.chats
        let hasStories = !store.storyChatIds.isEmpty || store.myStory != .none
        let storiesH = hasStories ? Self.storiesHeight : 0
        let tabsH = store.folders.isEmpty ? 0 : Self.tabsHeight
        let full = 3 + 44 + storiesH + Self.searchHeight + tabsH
        let offset = max(0, scrollOffset)
        let storiesVisible = max(0, storiesH - offset)
        let searchVisible = max(0, min(Self.searchHeight, Self.searchHeight - max(0, offset - storiesH)))

        ZStack(alignment: .top) {
            ScrollView {
                VStack(spacing: 0) {
                    Color.clear
                        .frame(height: full)
                        .background(GeometryReader { g in
                            Color.clear.preference(key: ChatListOffsetKey.self, value: g.frame(in: .named("chatlist")).minY)
                        })
                    LazyVStack(spacing: 0) {
                        ForEach(store.orderedIds, id: \.self) { id in
                            if let chat = store.chats[id] {
                                Button {
                                    navigator.push(.chat(id))
                                } label: {
                                    ChatRow(chat: chat, store: store, meId: telegram.me?.id, isPinned: store.isPinned(chat))
                                }
                                .buttonStyle(ChatRowButtonStyle(isPinned: store.isPinned(chat)))
                                .onAppear {
                                    if id == store.orderedIds.last { Task { await store.loadMore() } }
                                }
                            }
                        }
                    }
                }
            }
            .coordinateSpace(name: "chatlist")
            .onPreferenceChange(ChatListOffsetKey.self) { scrollOffset = -$0 }

            header(store: store, hasStories: hasStories, storiesVisible: storiesVisible, searchVisible: searchVisible)
        }
        .background(TG.plainBackground)
    }

    private func header(store: ChatStore, hasStories: Bool, storiesVisible: CGFloat, searchVisible: CGFloat) -> some View {
        let storiesFraction = storiesVisible / Self.storiesHeight
        return VStack(spacing: 0) {
            Color.clear.frame(height: 3)
            ZStack {
                HStack(spacing: 8) {
                    if hasStories, !store.storyChatIds.isEmpty {
                        CollapsedStories(chatIds: Array(store.storyChatIds.prefix(3)), store: store)
                            .opacity(1 - storiesFraction)
                    }
                    if telegram.connection != .ready { ProgressView().controlSize(.small) }
                    Text(title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(TG.primaryText)
                        .lineLimit(1)
                }
                .padding(.horizontal, 90)
                HStack(spacing: 0) {
                    NavTextButton(title: "Изм.") {}
                    Spacer(minLength: 0)
                    HStack(spacing: 0) {
                        NavIconButton(asset: "AddStoryIcon") {}
                        NavIconButton(asset: "ComposeIcon") {}
                    }
                    .padding(.trailing, 4)
                }
            }
            .frame(height: 44)

            if hasStories {
                collapsing(height: Self.storiesHeight, visible: storiesVisible) {
                    StoriesRow(items: storyItems(store))
                }
            }
            collapsing(height: Self.searchHeight, visible: searchVisible) {
                SearchPlaceholder()
                    .padding(.horizontal, 16)
            }
            if !store.folders.isEmpty {
                FolderTabsView(store: store)
            }
        }
        .frame(maxWidth: .infinity)
        .background(BarBackground().ignoresSafeArea(edges: .top))
        .overlay(alignment: .bottom) { Hairline(color: TG.navSeparator) }
    }

    /// Блок, который при сворачивании уезжает вверх под навбар и гаснет.
    private func collapsing<C: View>(height: CGFloat, visible: CGFloat, @ViewBuilder content: () -> C) -> some View {
        Color.clear
            .frame(height: visible)
            .overlay(alignment: .bottom) {
                content()
                    .frame(height: height)
                    .opacity(Double(max(0, (visible / height - 0.3) / 0.7)))
            }
            .clipped()
    }

    private func storyItems(_ store: ChatStore) -> [StoryItem] {
        var items: [StoryItem] = []
        if let me = telegram.me {
            let name = [me.firstName, me.lastName].filter { !$0.isEmpty }.joined(separator: " ")
            items.append(StoryItem(id: me.id, title: "Моя история", avatarTitle: name, colorIndex: me.accentColorId,
                                   path: store.path(for: me.profilePhoto?.small), ring: store.myStory, isMine: true))
        }
        for id in store.storyChatIds {
            guard let chat = store.chats[id] else { continue }
            let short = chat.privateUserId.flatMap { store.users[$0]?.firstName }.flatMap { $0.isEmpty ? nil : $0 } ?? chat.title
            items.append(StoryItem(id: id, title: short, avatarTitle: chat.title, colorIndex: chat.accentColorId,
                                   path: store.path(for: chat.photo), ring: chat.story, isMine: false))
        }
        return items
    }

    private var title: String {
        switch telegram.connection {
        case .waitingForNetwork: "Ожидание сети"
        case .connecting: "Соединение"
        case .updating: "Обновление"
        case .ready: "Чаты"
        }
    }
}

private struct ChatListOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// ChatListFilterTabContainerNode: Medium 14 (серый / акцент у выбранной), бейдж 18pt,
/// подчёркивание 3pt со скруглёнными верхними углами под выбранной, отступ 16 по краям.
struct FolderTabsView: View {
    let store: ChatStore

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 24) {
                ForEach(store.folders) { tab in
                    let selected = store.selectedList == tab.key
                    Button {
                        withAnimation(.easeInOut(duration: 0.25)) { store.selectedList = tab.key }
                    } label: {
                        HStack(spacing: 4) {
                            Text(tab.title)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(selected ? TG.link : TG.secondaryText)
                            if let unread = store.unreadByList[tab.key], unread.count > 0 {
                                Text("\(unread.count)")
                                    .font(.system(size: 14))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 5)
                                    .frame(minWidth: 18, minHeight: 18)
                                    .background(Capsule().fill(unread.unmuted > 0 ? TG.unreadActive : TG.unreadInactive))
                            }
                        }
                        .frame(height: 40)
                        .overlay(alignment: .bottom) {
                            if selected {
                                UnevenRoundedRectangle(topLeadingRadius: 1.5, topTrailingRadius: 1.5)
                                    .fill(TG.link)
                                    .frame(height: 3)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
        .frame(height: 40)
    }
}

/// Подсветка нажатия — цвет itemHighlightedBackgroundColor, как у ListView.
struct ChatRowButtonStyle: SwiftUI.ButtonStyle {
    let isPinned: Bool
    func makeBody(configuration: ButtonStyleConfiguration) -> some View {
        configuration.label
            .background(configuration.isPressed ? TG.chatHighlighted : (isPinned ? TG.pinnedBackground : TG.plainBackground))
    }
}

/// Поле поиска в шапке списка: 36pt, радиус 10, иконка + «Поиск» по центру.
struct SearchPlaceholder: View {
    var body: some View {
        HStack(spacing: 4) {
            Image("SearchIcon")
                .renderingMode(.template)
                .foregroundStyle(TG.searchPlaceholder)
            Text("Поиск")
                .font(.system(size: 17))
                .foregroundStyle(TG.searchPlaceholder)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 36)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(TG.searchField))
    }
}

// MARK: - Строка

/// Раскладка из ChatListItem.swift при стандартном размере шрифта:
/// высота 76, аватар 60 (x=10, y=8), контент с x=80 до правого края −8,
/// заголовок Medium 16 на y=8, текст Regular 15 с y=27 (две строки), дата Regular 14 на y=10,
/// бейдж 20pt внизу справа (y=41), разделитель от x=80.
struct ChatRow: View {
    let chat: ChatItem
    let store: ChatStore
    let meId: Int64?
    var isPinned = false

    private var isSaved: Bool { chat.privateUserId != nil && chat.privateUserId == meId }

    var body: some View {
        ZStack(alignment: .topLeading) {
            avatar
                .offset(x: 10, y: 8)

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    HStack(spacing: 4) {
                        Text(isSaved ? "Избранное" : chat.title)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(TG.primaryText)
                            .lineLimit(1)
                        if !isSaved, let uid = chat.privateUserId {
                            PeerBadge(user: store.users[uid])
                        }
                        if chat.isMuted {
                            Image("PeerMuted")
                                .renderingMode(.template)
                                .foregroundStyle(TG.muteIcon)
                        }
                    }
                    Spacer(minLength: 10)
                    HStack(spacing: 3) {
                        ReadStatusView(status: readStatus)
                        Text(dateText)
                            .font(.system(size: 14))
                            .foregroundStyle(TG.dateText)
                    }
                    .padding(.top, 2)
                }
                .frame(height: 20, alignment: .top)

                HStack(alignment: .bottom, spacing: 0) {
                    preview
                        .padding(.top, -1)
                    Spacer(minLength: 8)
                    trailingBadges
                        .padding(.bottom, 2)
                }
                .frame(height: 35, alignment: .top)
            }
            .padding(.leading, 80)
            .padding(.trailing, 8)
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, minHeight: 76, maxHeight: 76, alignment: .topLeading)
        .overlay(alignment: .bottom) {
            Hairline().padding(.leading, 80)
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder private var avatar: some View {
        // С историями аватар уменьшается внутри кольца (2pt у новых, 1.33 у просмотренных, зазор 2.5).
        let ring = isSaved ? StoryRing.none : chat.story
        return AvatarView(
            title: chat.title,
            colorIndex: chat.accentColorId,
            path: isSaved ? nil : store.path(for: chat.photo),
            diameter: ring == .none ? 60 : 60 - 2 * 4.5,
            isSavedMessages: isSaved
        )
        .frame(width: 60, height: 60)
        .overlay {
            switch ring {
            case .unseen:
                Circle().strokeBorder(LinearGradient(colors: TG.storyUnseen, startPoint: .topTrailing, endPoint: .bottomLeading), lineWidth: 2)
            case .seen:
                Circle().strokeBorder(TG.storySeen, lineWidth: 1.33)
            case .none:
                EmptyView()
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if !isSaved, store.isOnline(userId: chat.privateUserId) {
                Circle()
                    .fill(TG.onlineDot)
                    .frame(width: 10, height: 10)
                    .padding(2)
                    .background(Circle().fill(TG.plainBackground))
                    .offset(x: -2, y: -2)
            }
        }
    }

    // MARK: Текст

    @ViewBuilder private var preview: some View {
        if let typing = chat.typingText {
            Text(typing)
                .font(.system(size: 15))
                .foregroundStyle(TG.link)
                .lineLimit(1)
        } else if let draft = chat.draftText {
            (Text("Черновик: ").foregroundColor(TG.draftText) + Text(draft).foregroundColor(TG.messageText))
                .font(.system(size: 15))
                .lineLimit(2)
        } else if let author = authorName {
            VStack(alignment: .leading, spacing: -1) {
                Text(author)
                    .font(.system(size: 15))
                    .foregroundStyle(TG.primaryText)
                    .lineLimit(1)
                Text(MessagePreview.text(chat.lastMessage))
                    .font(.system(size: 15))
                    .foregroundStyle(TG.messageText)
                    .lineLimit(1)
            }
        } else {
            HStack(alignment: .top, spacing: 4) {
                if chat.lastMessage?.forwardInfo != nil {
                    Image("ForwardedIcon").renderingMode(.template).foregroundStyle(TG.messageText).padding(.top, 2)
                }
                if let thumb = mediaThumb {
                    Image(uiImage: thumb).resizable().scaledToFill()
                        .frame(width: 18, height: 18)
                        .clipShape(RoundedRectangle(cornerRadius: 2))
                        .padding(.top, 1)
                }
                Text(MessagePreview.text(chat.lastMessage))
                    .font(.system(size: 15))
                    .foregroundStyle(TG.messageText)
                    .lineLimit(mediaThumb == nil && chat.lastMessage?.forwardInfo == nil ? 2 : 1)
                    .multilineTextAlignment(.leading)
            }
        }
    }

    /// Миниатюра фото/видео перед подписью (minithumbnail из TDLib).
    private var mediaThumb: UIImage? {
        guard let m = chat.lastMessage else { return nil }
        let data: Data?
        switch m.content {
        case .messagePhoto(let p): data = p.photo.minithumbnail?.data
        case .messageVideo(let v): data = v.video.minithumbnail?.data
        case .messageAnimation(let a): data = a.animation.minithumbnail?.data
        default: data = nil
        }
        return data.flatMap(UIImage.init(data:))
    }

    /// В группах автор идёт отдельной строкой над текстом.
    private var authorName: String? {
        guard chat.isGroup, let message = chat.lastMessage, !MessagePreview.isService(message) else { return nil }
        if message.isOutgoing { return "Вы" }
        switch message.senderId {
        case .messageSenderUser(let s):
            return store.users[s.userId].map { $0.firstName.isEmpty ? $0.lastName : $0.firstName }
        case .messageSenderChat(let s):
            return store.chats[s.chatId]?.title
        }
    }

    @ViewBuilder private var trailingBadges: some View {
        let unread = chat.unreadCount
        HStack(spacing: 4) {
            if chat.unreadMentionCount > 0 {
                Text("@")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(TG.unreadActiveText)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(TG.unreadActive))
            }
            if unread > 0 || chat.isMarkedAsUnread {
                Text(unread > 0 ? Self.compact(unread) : " ")
                    .font(.system(size: 14).monospacedDigit())
                    .foregroundStyle(TG.unreadActiveText)
                    .padding(.horizontal, 6)
                    .frame(minWidth: 20, minHeight: 20)
                    .background(Capsule().fill(chat.isMuted ? TG.unreadInactive : TG.unreadActive))
            } else if isPinned {
                Image("PeerPinned")
                    .renderingMode(.template)
                    .foregroundStyle(TG.pinnedBadge)
            }
        }
    }

    private static func compact(_ n: Int) -> String {
        if n < 1000 { return "\(n)" }
        if n < 1_000_000 { return "\(n / 1000)K" }
        return "\(n / 1_000_000)M"
    }

    private var readStatus: ReadStatusView.Status {
        guard let m = chat.lastMessage, m.isOutgoing, !isSaved, !MessagePreview.isService(m) else { return .none }
        if case .messageSendingStatePending = m.sendingState { return .pending }
        if case .messageSendingStateFailed = m.sendingState { return .failed }
        return m.id <= chat.lastReadOutboxMessageId ? .read : .sent
    }

    private var dateText: String {
        guard let date = chat.lastMessage?.date, date > 0 else { return "" }
        return ChatDateFormat.listString(Foundation.Date(timeIntervalSince1970: TimeInterval(date)))
    }
}

// MARK: - Галочки

/// Одна/две галочки цвета checkmarkColor, часы для отправки — как ChatListStatusNode.
struct ReadStatusView: View {
    enum Status { case none, pending, sent, read, failed }
    let status: Status

    var body: some View {
        switch status {
        case .none:
            EmptyView()
        case .pending:
            Image(systemName: "clock")
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(TG.checkmark)
        case .failed:
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 14))
                .foregroundStyle(TG.destructive)
        case .sent:
            CheckShape().stroke(TG.checkmark, style: .init(lineWidth: 1.33, lineCap: .round, lineJoin: .round))
                .frame(width: 11, height: 9)
        case .read:
            ZStack(alignment: .leading) {
                CheckShape().stroke(TG.checkmark, style: .init(lineWidth: 1.33, lineCap: .round, lineJoin: .round))
                    .frame(width: 11, height: 9)
                CheckShape(tailOnly: true).stroke(TG.checkmark, style: .init(lineWidth: 1.33, lineCap: .round, lineJoin: .round))
                    .frame(width: 11, height: 9)
                    .offset(x: 4)
            }
            .frame(width: 15, height: 9, alignment: .leading)
        }
    }
}

struct CheckShape: Shape {
    var tailOnly = false
    func path(in r: CGRect) -> Path {
        var p = Path()
        if tailOnly {
            // Вторая галочка: только длинный штрих, короткий прячется под первой.
            p.move(to: CGPoint(x: r.width * 0.42, y: r.height * 0.86))
        } else {
            p.move(to: CGPoint(x: 0.5, y: r.height * 0.52))
            p.addLine(to: CGPoint(x: r.width * 0.36, y: r.height * 0.9))
        }
        p.addLine(to: CGPoint(x: r.width - 0.5, y: 0.6))
        return p
    }
}
