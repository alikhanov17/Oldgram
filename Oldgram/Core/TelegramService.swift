import Foundation
import Observation
import TDLibKit
import UIKit

/// Единственная точка общения с TDLib. Держит клиента и текущий шаг авторизации.
@MainActor
@Observable
final class TelegramService {
    enum AuthStep: Equatable {
        case loading
        case phone
        case code(CodeInfo)
        case password(hint: String)
        case registration
        case otherDevice(link: String)
        case unsupported(String)
        case ready
    }

    struct CodeInfo: Equatable {
        let phone: String
        let explanation: String
        let length: Int?
        let timeout: Int
        let canResend: Bool
    }

    enum Connection: Equatable { case waitingForNetwork, connecting, updating, ready }

    private(set) var step: AuthStep = .loading
    private(set) var me: User?
    private(set) var connection: Connection = .ready
    private(set) var countries: [CountryInfo] = []
    /// Двухбуквенный код страны по IP (TDLib getCountryCode).
    private(set) var detectedCountryCode: String?
    let chats = ChatStore()
    /// Боты из бокового меню (attach menu, showInSideMenu) — в «Настройках» идут отдельной секцией, как «Кошелёк».
    private(set) var settingsBots: [AttachmentMenuBot] = []
    private(set) var isBusy = false
    var errorText: String?
    /// Пользователь нажал «Изменить номер» на экране кода — показываем ввод номера поверх текущего состояния.
    var isEditingPhone = false

    /// Открытые сейчас чаты получают обновления напрямую.
    @ObservationIgnored private var histories: [Int64: WeakHistory] = [:]
    @ObservationIgnored private let manager = TDLibClientManager()
    @ObservationIgnored private var client: TDLibClient!

    init() {
        chats.service = self
        FileCenter.shared.service = self
        WallpaperPattern.shared.service = self
        ReactionAssets.shared.service = self
        CustomEmojiStore.shared.service = self
        makeClient()
    }

    private func makeClient() {
        client = manager.createClient { [weak self] data, client in
            guard let update = try? client.decoder.decode(Update.self, from: data) else { return }
            // Очередь обновлений последовательная; main.async сохраняет порядок.
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.handle(update) }
            }
        }
        Task { _ = try? await client.setLogVerbosityLevel(newVerbosityLevel: 1) }
    }

    // MARK: - Обновления

    private func handle(_ update: Update) {
        switch update {
        case .updateAuthorizationState(let u):
            apply(u.authorizationState)
        case .updateConnectionState(let u):
            switch u.state {
            case .connectionStateWaitingForNetwork: connection = .waitingForNetwork
            case .connectionStateConnecting, .connectionStateConnectingToProxy: connection = .connecting
            case .connectionStateUpdating: connection = .updating
            case .connectionStateReady: connection = .ready
            }
        default:
            break
        }
        if case .updateUser(let u) = update, u.user.id == me?.id { me = u.user }
        if case .updateAttachmentMenuBots(let u) = update { settingsBots = u.bots.filter(\.showInSideMenu) }
        chats.handle(update)
        for box in histories.values { box.value?.handle(update) }
    }

    private func apply(_ state: AuthorizationState) {
        switch state {
        case .authorizationStateWaitTdlibParameters:
            step = .loading
            Task { await sendParameters() }
        case .authorizationStateWaitPhoneNumber:
            isEditingPhone = false
            step = .phone
            Task { await loadCountries() }
        case .authorizationStateWaitCode(let s):
            isEditingPhone = false
            step = .code(Self.codeInfo(s.codeInfo))
        case .authorizationStateWaitPassword(let s):
            step = .password(hint: s.passwordHint)
        case .authorizationStateWaitRegistration:
            step = .registration
        case .authorizationStateWaitOtherDeviceConfirmation(let s):
            step = .otherDevice(link: s.link)
        case .authorizationStateWaitEmailAddress, .authorizationStateWaitEmailCode:
            step = .unsupported("Telegram просит подтвердить вход через почту. Это пока не поддерживается.")
        case .authorizationStateWaitPremiumPurchase:
            step = .unsupported("Для входа с этим номером Telegram требует Premium.")
        case .authorizationStateReady:
            step = .ready
            Task {
                me = try? await client.getMe()
                await chats.loadMore()
                _ = try? await client.loadActiveStories(storyList: .storyListMain)
            }
        case .authorizationStateLoggingOut, .authorizationStateClosing:
            step = .loading
        case .authorizationStateClosed:
            // После выхода клиент закрыт навсегда — нужен новый.
            me = nil
            chats.reset()
            step = .loading
            makeClient()
        }
    }

    private func sendParameters() async {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("tdlib", isDirectory: true)
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1"
        await run {
            _ = try await self.client.setTdlibParameters(
                apiHash: Secrets.apiHash,
                apiId: Secrets.apiId,
                applicationVersion: version,
                databaseDirectory: base.path,
                databaseEncryptionKey: Data(),
                deviceModel: UIDevice.current.model,
                filesDirectory: base.appendingPathComponent("files").path,
                systemLanguageCode: Locale.current.language.languageCode?.identifier ?? "en",
                systemVersion: UIDevice.current.systemVersion,
                useChatInfoDatabase: true,
                useFileDatabase: true,
                useMessageDatabase: true,
                useSecretChats: false,
                useTestDc: false
            )
        }
    }

    // MARK: - Действия

    func loadChats(list: ChatList, limit: Int) async throws {
        _ = try await client.loadChats(chatList: list, limit: limit)
    }

    func forward(messageIds: [Int64], from fromChatId: Int64, to chatId: Int64) {
        Task { _ = try? await client.forwardMessages(chatId: chatId, fromChatId: fromChatId, messageIds: messageIds, options: nil, removeCaption: false, sendCopy: false, topicId: nil) }
    }

    func translate(_ text: String) async -> String? {
        let lang = Locale.current.language.languageCode?.identifier ?? "ru"
        return try? await client.translateText(text: FormattedText(entities: [], text: text), toLanguageCode: lang, tone: nil).text
    }

    func addContact(userId: Int64) {
        guard let user = chats.users[userId] else { return }
        let contact = ImportedContact(firstName: user.firstName, lastName: user.lastName, note: nil, phoneNumber: user.phoneNumber)
        Task { _ = try? await client.addContact(contact: contact, sharePhoneNumber: false, userId: userId) }
    }

    func dismissActionBar(chatId: Int64) {
        Task { _ = try? await client.removeChatActionBar(chatId: chatId) }
    }

    func download(fileId: Int, priority: Int = 1) async {
        _ = try? await client.downloadFile(fileId: fileId, limit: 0, offset: 0, priority: priority, synchronous: false)
    }

    /// Узор обоев по умолчанию (BuiltinWallpaperData.default): pattern.tgv — это SVG в gzip.
    func defaultPatternPath() async -> String? {
        guard let background = try? await client.searchBackground(name: "fqv01SQemVIBAAAApND8LDRUhRU"),
              let file = background.document?.document else { return nil }
        if file.local.isDownloadingCompleted, !file.local.path.isEmpty { return file.local.path }
        let done = try? await client.downloadFile(fileId: file.id, limit: 0, offset: 0, priority: 16, synchronous: true)
        guard let done, done.local.isDownloadingCompleted, !done.local.path.isEmpty else { return nil }
        return done.local.path
    }

    func cancelDownload(fileId: Int) async {
        _ = try? await client.cancelDownloadFile(fileId: fileId, onlyIfPending: false)
    }

    func loadCountries() async {
        guard countries.isEmpty else { return }
        if let list = try? await client.getCountries() {
            countries = list.countries.filter { !$0.isHidden }.sorted { $0.name < $1.name }
        }
        if detectedCountryCode == nil {
            detectedCountryCode = try? await client.getCountryCode().text
        }
    }

    /// Форматирует номер по правилам страны: «+998 90 123 45 67».
    func phoneInfo(_ prefix: String) async -> PhoneNumberInfo? {
        try? await client.getPhoneNumberInfo(phoneNumberPrefix: prefix)
    }

    // MARK: - Чат

    func openHistory(chatId: Int64) -> ChatHistory {
        histories = histories.filter { $0.value.value != nil }
        let history = ChatHistory(chatId: chatId, service: self)
        histories[chatId] = WeakHistory(value: history)
        Task { _ = try? await client.openChat(chatId: chatId) }
        return history
    }

    func closeHistory(chatId: Int64) {
        histories[chatId] = nil
        Task { _ = try? await client.closeChat(chatId: chatId) }
    }

    func history(chatId: Int64, from: Int64, limit: Int) async -> [Message]? {
        try? await client.getChatHistory(chatId: chatId, fromMessageId: from, limit: limit, offset: 0, onlyLocal: false).messages
    }

    func message(chatId: Int64, id: Int64) async -> Message? {
        try? await client.getMessage(chatId: chatId, messageId: id)
    }

    func markRead(chatId: Int64, ids: [Int64]) {
        guard !ids.isEmpty else { return }
        Task { _ = try? await client.viewMessages(chatId: chatId, forceRead: true, messageIds: ids, source: .messageSourceChatHistory) }
    }

    func sendText(chatId: Int64, text: String, replyTo: Int64?) {
        let content = InputMessageContent.inputMessageText(
            InputMessageText(clearDraft: true, linkPreviewOptions: nil, text: FormattedText(entities: [], text: text))
        )
        send(chatId: chatId, content: content, replyTo: replyTo)
    }

    /// Фото или видео из галереи (файл уже лежит во временной папке).
    func sendMedia(chatId: Int64, path: String, isVideo: Bool, replyTo: Int64?) {
        let file = InputFile.inputFileLocal(InputFileLocal(path: path))
        let content: InputMessageContent
        if isVideo {
            let meta = MediaMeta.video(path)
            content = .inputMessageVideo(InputMessageVideo(
                caption: nil, hasSpoiler: false, selfDestructType: nil, showCaptionAboveMedia: false,
                video: InputVideo(addedStickerFileIds: [], cover: nil, duration: meta.duration, height: meta.height,
                                  startTimestamp: 0, supportsStreaming: true, thumbnail: nil, video: file, width: meta.width)
            ))
        } else {
            let size = MediaMeta.image(path)
            content = .inputMessagePhoto(InputMessagePhoto(
                caption: nil, hasSpoiler: false,
                photo: InputPhoto(addedStickerFileIds: [], height: size.height, photo: file, thumbnail: nil, video: nil, width: size.width),
                selfDestructType: nil, showCaptionAboveMedia: false
            ))
        }
        send(chatId: chatId, content: content, replyTo: replyTo)
    }

    private func send(chatId: Int64, content: InputMessageContent, replyTo: Int64?) {
        let reply = replyTo.map {
            InputMessageReplyTo.inputMessageReplyToMessage(InputMessageReplyToMessage(checklistTaskId: 0, messageId: $0, pollOptionId: "", quote: nil))
        }
        Task {
            do {
                _ = try await client.sendMessage(chatId: chatId, inputMessageContent: content, options: nil, replyMarkup: nil, replyTo: reply, topicId: nil)
            } catch let e as TDLibKit.Error {
                errorText = e.message
            } catch {}
        }
    }

    func editText(chatId: Int64, messageId: Int64, text: String) {
        let content = InputMessageContent.inputMessageText(
            InputMessageText(clearDraft: true, linkPreviewOptions: nil, text: FormattedText(entities: [], text: text))
        )
        Task { _ = try? await client.editMessageText(chatId: chatId, inputMessageContent: content, messageId: messageId, replyMarkup: nil) }
    }

    func editCaption(chatId: Int64, messageId: Int64, text: String) {
        Task { _ = try? await client.editMessageCaption(caption: FormattedText(entities: [], text: text), chatId: chatId, messageId: messageId, replyMarkup: nil, showCaptionAboveMedia: nil) }
    }

    func deleteMessages(chatId: Int64, ids: [Int64], revoke: Bool) {
        Task { _ = try? await client.deleteMessages(chatId: chatId, messageIds: ids, revoke: revoke) }
    }

    /// Верхние реакции для меню: (эмодзи, id премиум-эмодзи).
    func availableReactions(chatId: Int64, messageId: Int64) async -> [(String?, Int64?)] {
        guard let r = try? await client.getMessageAvailableReactions(chatId: chatId, messageId: messageId, rowSize: 7) else { return [] }
        var all: [AvailableReaction] = r.topReactions
        all.append(contentsOf: r.recentReactions)
        all.append(contentsOf: r.popularReactions)
        let mapped: [(String?, Int64?)] = all.compactMap { (a: AvailableReaction) -> (String?, Int64?)? in
            switch a.type {
            case .reactionTypeEmoji(let e): return (e.emoji, nil)
            case .reactionTypeCustomEmoji(let c): return (nil, c.customEmojiId.rawValue)
            case .reactionTypePaid: return nil
            }
        }
        return mapped.reduce(into: [(String?, Int64?)]()) { acc, item in
            if !acc.contains(where: { $0.0 == item.0 && $0.1 == item.1 }) { acc.append(item) }
        }
    }

    func emojiReaction(_ emoji: String) async -> EmojiReaction? {
        try? await client.getEmojiReaction(emoji: emoji)
    }

    func messageProperties(chatId: Int64, messageId: Int64) async -> MessageProperties? {
        try? await client.getMessageProperties(chatId: chatId, messageId: messageId)
    }

    /// Когда собеседник прочитал исходящее (только личные чаты, TDLib сам знает, можно ли).
    func readDate(chatId: Int64, messageId: Int64) async -> Int? {
        guard let r = try? await client.getMessageReadDate(chatId: chatId, messageId: messageId),
              case .messageReadDateRead(let d) = r else { return nil }
        return d.readDate
    }

    func toggleReaction(chatId: Int64, messageId: Int64, emoji: String?, customEmojiId: Int64?, remove: Bool) {
        let type: ReactionType = emoji.map { .reactionTypeEmoji(ReactionTypeEmoji(emoji: $0)) }
            ?? .reactionTypeCustomEmoji(ReactionTypeCustomEmoji(customEmojiId: TdInt64(customEmojiId ?? 0)))
        Task {
            if remove {
                _ = try? await client.removeMessageReaction(chatId: chatId, messageId: messageId, reactionType: type)
            } else {
                _ = try? await client.addMessageReaction(chatId: chatId, isBig: false, messageId: messageId, reactionType: type, updateRecentReactions: true)
            }
        }
    }

    func setPinned(chatId: Int64, messageId: Int64, pinned: Bool) {
        Task {
            if pinned {
                _ = try? await client.pinChatMessage(chatId: chatId, disableNotification: false, messageId: messageId, onlyForSelf: false)
            } else {
                _ = try? await client.unpinChatMessage(chatId: chatId, messageId: messageId)
            }
        }
    }

    func repliedMessage(chatId: Int64, messageId: Int64) async -> Message? {
        try? await client.getRepliedMessage(chatId: chatId, messageId: messageId)
    }

    /// Строка под именем в шапке чата: «в сети», «был(а) недавно», «N участников».
    func chatSubtitle(_ chat: ChatItem) async -> String? {
        switch chat.type {
        case .chatTypeSupergroup(let s):
            guard let g = try? await client.getSupergroup(supergroupId: s.supergroupId), g.memberCount > 0 else { return nil }
            return s.isChannel ? Plural.subscribers(g.memberCount) : Plural.members(g.memberCount)
        case .chatTypeBasicGroup(let b):
            guard let g = try? await client.getBasicGroup(basicGroupId: b.basicGroupId) else { return nil }
            return Plural.members(g.memberCount)
        default:
            return nil
        }
    }

    /// Сведения для профиля: «о себе» / описание, юзернейм, ссылка, телефон.
    struct ProfileInfo {
        var about: String?
        var username: String?
        var phone: String?
        var link: String?
        var birthday: String?
        var canCall = false
        var supportsVideo = false
    }

    func profileInfo(_ chat: ChatItem) async -> ProfileInfo {
        var info = ProfileInfo()
        switch chat.type {
        case .chatTypePrivate(let p):
            let user = chats.users[p.userId]
            info.username = user?.usernames?.activeUsernames.first.map { "@" + $0 }
            if let phone = user?.phoneNumber, !phone.isEmpty {
                if let f = await phoneInfo(phone) { info.phone = "+\(f.countryCallingCode) \(f.formattedPhoneNumber)" } else { info.phone = "+" + phone }
            }
            if let full = try? await client.getUserFullInfo(userId: p.userId) {
                info.about = full.bio?.text.isEmpty == false ? full.bio?.text : nil
                info.canCall = full.canBeCalled
                info.supportsVideo = full.supportsVideoCalls
                if let b = full.birthdate {
                    let months = ["января", "февраля", "марта", "апреля", "мая", "июня", "июля", "августа", "сентября", "октября", "ноября", "декабря"]
                    var text = "\(b.day) \(months[max(0, min(11, b.month - 1))])"
                    if b.year > 0 { text += " \(b.year)" }
                    info.birthday = text
                }
            }
        case .chatTypeSupergroup(let s):
            if let g = try? await client.getSupergroup(supergroupId: s.supergroupId), let name = g.usernames?.activeUsernames.first {
                info.link = "t.me/" + name
            }
            if let full = try? await client.getSupergroupFullInfo(supergroupId: s.supergroupId) {
                info.about = full.description.isEmpty ? nil : full.description
                if info.link == nil, let l = full.inviteLink?.inviteLink { info.link = l.replacingOccurrences(of: "https://", with: "") }
            }
        case .chatTypeBasicGroup(let b):
            if let full = try? await client.getBasicGroupFullInfo(basicGroupId: b.basicGroupId) {
                info.about = full.description.isEmpty ? nil : full.description
            }
        default:
            break
        }
        return info
    }

    func searchMedia(chatId: Int64, filter: SearchMessagesFilter, limit: Int = 60) async -> [Message] {
        (try? await client.searchChatMessages(chatId: chatId, filter: filter, fromMessageId: 0, limit: limit, offset: 0, query: "", senderId: nil, topicId: nil))?.messages ?? []
    }

    func setMuted(chatId: Int64, muted: Bool) {
        let settings = ChatNotificationSettings(
            disableMentionNotifications: false, disablePinnedMessageNotifications: false,
            muteFor: muted ? Int(Int32.max) : 0, muteStories: false, showPreview: true, showStoryPoster: true,
            soundId: TdInt64(0), storySoundId: TdInt64(0),
            useDefaultDisableMentionNotifications: true, useDefaultDisablePinnedMessageNotifications: true,
            useDefaultMuteFor: false, useDefaultMuteStories: true, useDefaultShowPreview: true, useDefaultShowStoryPoster: true,
            useDefaultSound: true, useDefaultStorySound: true)
        Task { _ = try? await client.setChatNotificationSettings(chatId: chatId, notificationSettings: settings) }
    }

    func customEmojiStickers(_ ids: [Int64]) async -> [Sticker]? {
        try? await client.getCustomEmojiStickers(customEmojiIds: ids.map { TdInt64($0) }).stickers
    }

    func activeSessionsCount() async -> Int? {
        try? await client.getActiveSessions().sessions.count
    }

    func submitPhone(_ phone: String) async {
        await run {
            _ = try await self.client.setAuthenticationPhoneNumber(phoneNumber: phone, settings: nil)
        }
    }

    func submitCode(_ code: String) async {
        await run { _ = try await self.client.checkAuthenticationCode(code: code) }
    }

    func resendCode() async {
        await run { _ = try await self.client.resendAuthenticationCode(reason: .resendCodeReasonUserRequest) }
    }

    func submitPassword(_ password: String) async {
        await run { _ = try await self.client.checkAuthenticationPassword(password: password) }
    }

    func register(firstName: String, lastName: String) async {
        await run {
            _ = try await self.client.registerUser(disableNotification: false, firstName: firstName, lastName: lastName)
        }
    }

    func logOut() async {
        await run { _ = try await self.client.logOut() }
    }

    private func run(_ op: @escaping () async throws -> Void) async {
        isBusy = true
        errorText = nil
        defer { isBusy = false }
        do {
            try await op()
        } catch let e as TDLibKit.Error {
            errorText = Self.humanize(e)
        } catch {
            errorText = error.localizedDescription
        }
    }

    // MARK: - Тексты

    private static func codeInfo(_ info: AuthenticationCodeInfo) -> CodeInfo {
        let explanation: String
        var length: Int?
        switch info.type {
        case .authenticationCodeTypeTelegramMessage(let t):
            explanation = "Мы отправили код в Telegram на другом вашем устройстве."
            length = t.length
        case .authenticationCodeTypeSms(let t):
            explanation = "Мы отправили SMS с кодом."
            length = t.length
        case .authenticationCodeTypeCall(let t):
            explanation = "Сейчас вам позвонят и продиктуют код."
            length = t.length
        case .authenticationCodeTypeFragment(let t):
            explanation = "Код отправлен на fragment.com."
            length = t.length
        default:
            explanation = "Введите код, который пришёл вам."
        }
        return CodeInfo(
            phone: info.phoneNumber,
            explanation: explanation,
            length: length,
            timeout: info.timeout,
            canResend: info.nextType != nil
        )
    }

    private static func humanize(_ e: TDLibKit.Error) -> String {
        let m = e.message
        if m.hasPrefix("PHONE_NUMBER_INVALID") { return "Неверный номер телефона." }
        if m.hasPrefix("PHONE_NUMBER_BANNED") { return "Этот номер заблокирован в Telegram." }
        if m.hasPrefix("PHONE_CODE_INVALID") { return "Неверный код." }
        if m.hasPrefix("PHONE_CODE_EXPIRED") { return "Код устарел. Запросите новый." }
        if m.hasPrefix("PASSWORD_HASH_INVALID") { return "Неверный пароль." }
        if m.hasPrefix("FIRSTNAME_INVALID") { return "Неверное имя." }
        if m.hasPrefix("FLOOD_WAIT") || e.code == 429 { return "Слишком много попыток. Попробуйте позже." }
        return m
    }
}

private struct WeakHistory {
    weak var value: ChatHistory?
}

enum Plural {
    static func form(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
        let m10 = n % 10, m100 = n % 100
        if m10 == 1 && m100 != 11 { return one }
        if (2...4).contains(m10) && !(12...14).contains(m100) { return few }
        return many
    }
    static func members(_ n: Int) -> String { "\(n) " + form(n, "участник", "участника", "участников") }
    static func subscribers(_ n: Int) -> String { "\(n) " + form(n, "подписчик", "подписчика", "подписчиков") }
}
