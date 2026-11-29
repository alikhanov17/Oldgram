import SwiftUI

/// Корень после входа: один стек навигации, таббар внутри корневого экрана —
/// при переходе в чат он уезжает вместе с экраном, как в Telegram.
struct MainView: View {
    @Environment(TelegramService.self) private var telegram
    @State private var tab: MainTab = .chats
    @State private var navigator = Navigator()

    var body: some View {
        TGNavigationStack(navigator: navigator, telegram: telegram) {
            // Таббар поверх контента: списки прокручиваются под ним и просвечивают через размытие.
            ZStack {
                ContactsScreen().opacity(tab == .contacts ? 1 : 0)
                ChatListScreen().opacity(tab == .chats ? 1 : 0)
                SettingsScreen().opacity(tab == .settings ? 1 : 0)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                TGTabBar(selection: $tab, badges: [.chats: telegram.chats.totalUnread])
            }
        }
        .ignoresSafeArea()
        .onAppear {
            navigator.makePage = { route in
                switch route {
                case .chat(let id): AnyView(ChatScreen(chatId: id))
                case .profile(let id): AnyView(ProfileScreen(chatId: id))
                }
            }
        }
    }
}

/// Шапка чата: «‹» с числом непрочитанных (или «Чаты»), имя и статус, аватар 37; под ней переписка на UIKit.
struct ChatScreen: View {
    @Environment(TelegramService.self) private var telegram
    @Environment(Navigator.self) private var navigator
    let chatId: Int64
    @State private var groupSubtitle: String?
    @State private var phoneTitle: String?
    @State private var state = ChatScreenState()
    /// «был(а) 5 минут назад» стареет — пересчитываем раз в 30 секунд.
    @State private var now = Foundation.Date()

    var body: some View {
        let chat = telegram.chats.chats[chatId]
        let isSaved = chat?.privateUserId != nil && chat?.privateUserId == telegram.me?.id
        let bar = actionBarTitle(chat)
        // Переписка во весь экран, навбар сверху полупрозрачный — обои и сообщения видны сквозь размытие.
        ZStack(alignment: .top) {
            ChatControllerView(chatId: chatId, service: telegram, state: state, topExtra: state.actionBarHeight)
                .ignoresSafeArea()
            VStack(spacing: 0) {
                if state.isSelecting {
                    TGNavigationBar(title: "Выбрано: \(state.selectedCount)", leading: { EmptyView() }, trailing: {
                        NavTextButton(title: "Отмена") { state.cancelSelection?() }
                    })
                } else {
                    let status = isSaved ? nil : subtitle(chat)
                    TGNavigationBar(title: isSaved ? "Избранное" : (phoneTitle ?? chat?.title ?? ""), subtitle: status?.0,
                                    titleBadge: isSaved ? nil : chat?.privateUserId.flatMap { telegram.chats.users[$0] },
                                    subtitleActive: status?.1 ?? false,
                                    onTitleTap: isSaved ? nil : { navigator.push(.profile(chatId)) }, leading: {
                        BackWithBadge(unread: otherUnread)
                    }, trailing: {
                        if let chat {
                            AvatarView(title: chat.title, colorIndex: chat.accentColorId,
                                       path: isSaved ? nil : telegram.chats.path(for: chat.photo), diameter: 37, isSavedMessages: isSaved)
                                .padding(.trailing, 10)
                                .onTapGesture { if !isSaved { navigator.push(.profile(chatId)) } }
                        }
                    })
                }
                if let bar, !state.isSelecting {
                    ActionBarView(title: bar, onTap: {
                        if let uid = chat?.privateUserId { telegram.addContact(userId: uid) }
                        telegram.dismissActionBar(chatId: chatId)
                    }, onClose: { telegram.dismissActionBar(chatId: chatId) })
                }
            }
        }
        .ignoresSafeArea(.keyboard)
        .onChange(of: bar == nil) { _, hidden in state.actionBarHeight = hidden ? 0 : ActionBarView.height }
        .onAppear { state.actionBarHeight = bar == nil ? 0 : ActionBarView.height }
        .task(id: chatId) {
            if let chat { groupSubtitle = await telegram.chatSubtitle(chat) }
            phoneTitle = await nonContactPhone(chat)
        }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { now = $0 }
        .sheet(item: $state.forwardRequest) { req in
            ForwardPicker { target in
                telegram.forward(messageIds: req.messageIds, from: req.fromChatId, to: target)
            }
        }
        .sheet(item: $state.translation) { req in
            TranslationSheet(original: req.original)
                .presentationDetents([.medium, .large])
        }
    }

    /// Непрочитанные в остальных чатах — синий кружок на кнопке «назад».
    private var otherUnread: Int {
        let this = telegram.chats.chats[chatId]
        let own = (this?.isMuted ?? true) ? 0 : (this?.unreadCount ?? 0)
        return max(0, telegram.chats.totalUnread - own)
    }

    /// «Добавить <имя> в контакты» для незнакомых собеседников.
    private func actionBarTitle(_ chat: ChatItem?) -> String? {
        guard let chat, let bar = chat.actionBar, let uid = chat.privateUserId else { return nil }
        switch bar {
        case .chatActionBarAddContact, .chatActionBarReportAddBlock:
            let name = telegram.chats.users[uid]?.firstName ?? chat.title
            return "Добавить \(name) в контакты"
        default:
            return nil
        }
    }

    /// Текст под именем и подсвечивать ли его (в сети / печатает).
    private func subtitle(_ chat: ChatItem?) -> (String, Bool)? {
        guard let chat else { return nil }
        if let typing = chat.typingText { return (typing, true) }
        if let userId = chat.privateUserId {
            if let user = telegram.chats.users[userId], case .userTypeBot = user.type { return ("бот", false) }
            return UserStatusText.presence(telegram.chats.statuses[userId] ?? telegram.chats.users[userId]?.status, now: now)
        }
        return groupSubtitle.map { ($0, false) }
    }

    /// Как ChatTitleView: собеседник не в контактах и с видимым номером — в заголовке номер.
    private func nonContactPhone(_ chat: ChatItem?) async -> String? {
        guard let uid = chat?.privateUserId, uid != telegram.me?.id, let user = telegram.chats.users[uid],
              !user.isContact, !user.isSupport, !user.phoneNumber.isEmpty else { return nil }
        if case .userTypeBot = user.type { return nil }
        if let info = await telegram.phoneInfo(user.phoneNumber) {
            return "+\(info.countryCallingCode) \(info.formattedPhoneNumber)"
        }
        return "+" + user.phoneNumber
    }
}

/// «‹» + синий кружок с числом (как в Telegram), без непрочитанных — «‹ Чаты».
struct BackWithBadge: View {
    let unread: Int
    @Environment(Navigator.self) private var navigator

    var body: some View {
        Button { navigator.pop() } label: {
            HStack(spacing: 6) {
                BackArrowShape().fill(TG.accent).frame(width: 13, height: 22)
                if unread > 0 {
                    Text(unread > 999 ? "\(unread / 1000)K" : "\(unread)")
                        .font(.system(size: 14).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .frame(minWidth: 22, minHeight: 22)
                        .background(Capsule().fill(TG.accent))
                } else {
                    Text("Чаты").font(.system(size: 17)).foregroundStyle(TG.accent)
                }
            }
            .padding(.leading, 8)
            .padding(.trailing, 8)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Плашка под шапкой: синий текст по центру, крестик в круге справа, тот же размытый фон.
struct ActionBarView: View {
    static let height: CGFloat = 40
    let title: String
    let onTap: () -> Void
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Button(action: onTap) {
                Text(title)
                    .font(.system(size: 15))
                    .foregroundStyle(TG.link)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(.plain)
            HStack {
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle")
                        .font(.system(size: 20, weight: .light))
                        .foregroundStyle(TG.link)
                        .frame(width: 44, height: 40)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(height: Self.height)
        .background(BarBackground())
        .overlay(alignment: .bottom) { Hairline(color: TG.navSeparator) }
    }
}

extension UIColor {
    var swiftUI: Color { Color(uiColor: self) }
}

struct ContactsScreen: View {
    var body: some View {
        ScrollView { Color.clear.frame(height: 1) }
            .safeAreaInset(edge: .top, spacing: 0) {
                TGNavigationBar(title: "Контакты", leading: {
                    NavTextButton(title: "Сортировка") {}
                }, trailing: {
                    NavTextButton(title: "+") {}
                })
            }
            .background(TG.plainBackground)
    }
}
