import Foundation
import Observation
import TDLibKit

/// Список чатов: основной, архив или папка.
enum ListKey: Hashable {
    case main, archive, folder(Int)

    init(_ list: ChatList) {
        switch list {
        case .chatListMain: self = .main
        case .chatListArchive: self = .archive
        case .chatListFolder(let f): self = .folder(f.chatFolderId)
        }
    }

    var tdList: ChatList {
        switch self {
        case .main: .chatListMain
        case .archive: .chatListArchive
        case .folder(let id): .chatListFolder(ChatListFolder(chatFolderId: id))
        }
    }
}

/// Кольцо историй вокруг аватара: непросмотренные — градиент, просмотренные — серое.
enum StoryRing: Equatable { case none, unseen, seen }

struct FolderTab: Identifiable, Equatable {
    let key: ListKey
    let title: String
    var id: ListKey { key }
}

/// Одна строка списка чатов. Класс, чтобы обновлялась только изменившаяся строка.
@MainActor
@Observable
final class ChatItem: Identifiable {
    let id: Int64
    var title: String
    var type: ChatType
    var photo: File?
    var accentColorId: Int
    var lastMessage: Message?
    var order: Int64 = 0
    var isPinned = false
    var unreadCount: Int
    var unreadMentionCount: Int
    var isMarkedAsUnread: Bool
    var lastReadOutboxMessageId: Int64
    var muteFor: Int
    var draftText: String?
    var typingText: String?
    var orders: [ListKey: Int64] = [:]
    var pinnedIn: Set<ListKey> = []
    var actionBar: ChatActionBar?
    var story: StoryRing = .none

    init(chat: Chat) {
        id = chat.id
        title = chat.title
        type = chat.type
        photo = chat.photo?.small
        accentColorId = chat.accentColorId
        lastMessage = chat.lastMessage
        unreadCount = chat.unreadCount
        unreadMentionCount = chat.unreadMentionCount
        isMarkedAsUnread = chat.isMarkedAsUnread
        lastReadOutboxMessageId = chat.lastReadOutboxMessageId
        muteFor = chat.notificationSettings.muteFor
        draftText = ChatItem.draftText(chat.draftMessage)
        actionBar = chat.actionBar
        apply(positions: chat.positions)
    }

    var isMuted: Bool { muteFor > 0 }

    var privateUserId: Int64? {
        switch type {
        case .chatTypePrivate(let p): return p.userId
        case .chatTypeSecret(let s): return s.userId
        default: return nil
        }
    }

    var isChannel: Bool {
        if case .chatTypeSupergroup(let s) = type { return s.isChannel }
        return false
    }

    var isGroup: Bool {
        switch type {
        case .chatTypeBasicGroup: return true
        case .chatTypeSupergroup(let s): return !s.isChannel
        default: return false
        }
    }

    func apply(positions: [ChatPosition]) {
        for p in positions { apply(position: p) }
    }

    func apply(position p: ChatPosition) {
        let key = ListKey(p.list)
        orders[key] = p.order.rawValue
        if p.isPinned { pinnedIn.insert(key) } else { pinnedIn.remove(key) }
        if key == .main {
            order = p.order.rawValue
            isPinned = p.isPinned
        }
    }

    static func draftText(_ draft: DraftMessage?) -> String? {
        guard let draft, case .draftMessageContentText(let t) = draft.content else { return nil }
        let text = t.text.text
        return text.isEmpty ? nil : text
    }
}

/// Список чатов «Все чаты» и всё, что нужно для его отрисовки: пользователи, файлы аватарок, статусы.
@MainActor
@Observable
final class ChatStore {
    private(set) var chats: [Int64: ChatItem] = [:]
    private(set) var orderedIds: [Int64] = []
    private(set) var users: [Int64: User] = [:]
    private(set) var statuses: [Int64: UserStatus] = [:]
    /// fileId → локальный путь скачанного файла.
    private(set) var filePaths: [Int: String] = [:]
    private(set) var isLoadingMore = false
    private(set) var reachedEnd = false
    /// Папки пользователя; «Все» идёт первой.
    private(set) var folders: [FolderTab] = []
    private(set) var unreadByList: [ListKey: (count: Int, unmuted: Int)] = [:]
    /// Чаты с активными историями в основном списке (storyListMain) и их порядок от TDLib.
    private(set) var storyOrder: [Int64: Int64] = [:]
    /// Свои истории — кольцо вокруг «Моя история».
    private(set) var myStory: StoryRing = .none
    var storyChatIds: [Int64] { storyOrder.sorted { $0.value > $1.value }.map(\.key) }
    var selectedList: ListKey = .main {
        didSet {
            guard oldValue != selectedList else { return }
            reachedEndLists.remove(selectedList)
            reorder()
            Task { await loadMore() }
        }
    }
    @ObservationIgnored private var reachedEndLists: Set<ListKey> = []

    @ObservationIgnored weak var service: TelegramService?
    @ObservationIgnored private var requestedFiles: Set<Int> = []
    @ObservationIgnored private var typingTasks: [Int64: Task<Void, Never>] = [:]

    var totalUnread: Int {
        chats.values.reduce(0) { $0 + ($1.isMuted || $1.order == 0 ? 0 : $1.unreadCount) }
    }

    func reset() {
        chats = [:]
        orderedIds = []
        storyOrder = [:]
        myStory = .none
        users = [:]
        statuses = [:]
        filePaths = [:]
        requestedFiles = []
        reachedEnd = false
        reachedEndLists = []
        folders = []
        selectedList = .main
    }

    // MARK: - Обновления

    func handle(_ update: Update) {
        switch update {
        case .updateNewChat(let u):
            chats[u.chat.id] = ChatItem(chat: u.chat)
            reorder()
        case .updateChatTitle(let u):
            chats[u.chatId]?.title = u.title
        case .updateChatPhoto(let u):
            chats[u.chatId]?.photo = u.photo?.small
        case .updateChatLastMessage(let u):
            guard let chat = chats[u.chatId] else { return }
            chat.lastMessage = u.lastMessage
            chat.apply(positions: u.positions)
            reorder()
        case .updateChatPosition(let u):
            guard let chat = chats[u.chatId] else { return }
            chat.apply(position: u.position)
            reorder()
        case .updateChatFolders(let u):
            var tabs = u.chatFolders.map { FolderTab(key: .folder($0.id), title: $0.name.text.text) }
            tabs.insert(FolderTab(key: .main, title: "Все"), at: min(max(0, u.mainChatListPosition), tabs.count))
            folders = tabs.count > 1 ? tabs : []
        case .updateUnreadChatCount(let u):
            unreadByList[ListKey(u.chatList)] = (u.unreadCount, u.unreadUnmutedCount)
        case .updateChatActiveStories(let u):
            let a = u.activeStories
            let ring: StoryRing = a.stories.isEmpty ? .none : (a.stories.contains { $0.storyId > a.maxReadStoryId } ? .unseen : .seen)
            chats[a.chatId]?.story = ring
            if a.chatId == service?.me?.id {
                myStory = ring
            } else if case .storyListMain? = a.list, !a.stories.isEmpty {
                storyOrder[a.chatId] = a.order
            } else {
                storyOrder[a.chatId] = nil
            }
        case .updateChatActionBar(let u):
            chats[u.chatId]?.actionBar = u.actionBar
        case .updateChatDraftMessage(let u):
            guard let chat = chats[u.chatId] else { return }
            chat.draftText = ChatItem.draftText(u.draftMessage)
            chat.apply(positions: u.positions)
            reorder()
        case .updateChatReadInbox(let u):
            chats[u.chatId]?.unreadCount = u.unreadCount
        case .updateChatReadOutbox(let u):
            chats[u.chatId]?.lastReadOutboxMessageId = u.lastReadOutboxMessageId
        case .updateChatUnreadMentionCount(let u):
            chats[u.chatId]?.unreadMentionCount = u.unreadMentionCount
        case .updateChatIsMarkedAsUnread(let u):
            chats[u.chatId]?.isMarkedAsUnread = u.isMarkedAsUnread
        case .updateChatNotificationSettings(let u):
            chats[u.chatId]?.muteFor = u.notificationSettings.muteFor
        case .updateChatAccentColors(let u):
            chats[u.chatId]?.accentColorId = u.accentColorId
        case .updateUser(let u):
            users[u.user.id] = u.user
            statuses[u.user.id] = u.user.status
        case .updateUserStatus(let u):
            statuses[u.userId] = u.status
        case .updateFile(let u):
            FileCenter.shared.update(u.file)
            if u.file.local.isDownloadingCompleted, !u.file.local.path.isEmpty {
                filePaths[u.file.id] = u.file.local.path
            }
        case .updateChatAction(let u):
            handleTyping(u)
        default:
            break
        }
    }

    private func reorder() {
        let key = selectedList
        orderedIds = chats.values
            .compactMap { c in c.orders[key].flatMap { $0 != 0 ? (c.id, $0) : nil } }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }

    func isPinned(_ chat: ChatItem) -> Bool { chat.pinnedIn.contains(selectedList) }

    private func handleTyping(_ u: UpdateChatAction) {
        guard u.topicId == nil, let chat = chats[u.chatId] else { return }
        typingTasks[u.chatId]?.cancel()
        let text: String?
        switch u.action {
        case .chatActionCancel: text = nil
        case .chatActionRecordingVoiceNote: text = "записывает аудио"
        case .chatActionRecordingVideoNote: text = "записывает видео"
        case .chatActionUploadingPhoto: text = "отправляет фото"
        case .chatActionUploadingVideo: text = "отправляет видео"
        case .chatActionUploadingDocument: text = "отправляет файл"
        case .chatActionChoosingSticker: text = "выбирает стикер"
        default: text = "печатает"
        }
        guard var text else { chat.typingText = nil; return }
        if chat.isGroup, case .messageSenderUser(let s) = u.senderId, let user = users[s.userId] {
            text = "\(user.firstName) \(text)"
        }
        chat.typingText = text + "…"
        // TDLib присылает действие повторно каждые ~5 с; без повтора — гасим.
        typingTasks[u.chatId] = Task { [weak chat] in
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { chat?.typingText = nil }
        }
    }

    // MARK: - Загрузка

    func loadMore() async {
        let key = selectedList
        guard !isLoadingMore, !reachedEndLists.contains(key), let service else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            try await service.loadChats(list: key.tdList, limit: 40)
        } catch {
            // 404 — все чаты этого списка уже загружены.
            reachedEndLists.insert(key)
        }
    }

    /// Путь к файлу, если он уже скачан; иначе ставит его в очередь на скачивание.
    func path(for file: File?) -> String? {
        guard let file else { return nil }
        if let p = filePaths[file.id] { return p }
        if file.local.isDownloadingCompleted, !file.local.path.isEmpty {
            return file.local.path
        }
        if !requestedFiles.contains(file.id), file.local.canBeDownloaded {
            requestedFiles.insert(file.id)
            Task { await service?.download(fileId: file.id) }
        }
        return nil
    }

    func isOnline(userId: Int64?) -> Bool {
        guard let userId, let user = users[userId], user.type == .userTypeRegular else { return false }
        if case .userStatusOnline = statuses[userId] ?? user.status { return true }
        return false
    }
}
