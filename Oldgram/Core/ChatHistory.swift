import Foundation
import TDLibKit

/// История одного открытого чата. Сообщения от новых к старым — так их удобно показывать в перевёрнутой таблице.
@MainActor
final class ChatHistory {
    let chatId: Int64
    private(set) var messages: [Message] = []
    private(set) var isLoading = false
    private(set) var reachedStart = false

    /// Вызывается после любого изменения списка.
    var onChange: (() -> Void)?

    private weak var service: TelegramService?

    init(chatId: Int64, service: TelegramService) {
        self.chatId = chatId
        self.service = service
    }

    // MARK: Загрузка

    /// Первый запрос TDLib часто отдаёт 1–2 сообщения из кэша — дозапрашиваем, пока не наберётся экран.
    func loadInitial() async {
        await loadOlder()
        var attempts = 0
        while messages.count < 30, !reachedStart, attempts < 4 {
            attempts += 1
            await loadOlder()
        }
    }

    func loadOlder() async {
        guard !isLoading, !reachedStart, let service else { return }
        isLoading = true
        defer { isLoading = false }
        let from = messages.last?.id ?? 0
        guard let batch = await service.history(chatId: chatId, from: from, limit: 50) else { return }
        let known = Set(messages.map(\.id))
        let fresh = batch.filter { !known.contains($0.id) }
        if fresh.isEmpty { reachedStart = true; return }
        messages.append(contentsOf: fresh)
        messages.sort { $0.id > $1.id }
        onChange?()
    }

    // MARK: Обновления

    func handle(_ update: Update) {
        switch update {
        case .updateNewMessage(let u) where u.message.chatId == chatId:
            guard !messages.contains(where: { $0.id == u.message.id }) else { return }
            messages.insert(u.message, at: 0)
            messages.sort { $0.id > $1.id }
            onChange?()
        case .updateMessageSendSucceeded(let u) where u.message.chatId == chatId:
            replace(id: u.oldMessageId, with: u.message)
        case .updateMessageSendFailed(let u) where u.message.chatId == chatId:
            replace(id: u.oldMessageId, with: u.message)
        case .updateDeleteMessages(let u) where u.chatId == chatId && u.isPermanent:
            let ids = Set(u.messageIds)
            messages.removeAll { ids.contains($0.id) }
            onChange?()
        case .updateMessageContent(let u) where u.chatId == chatId:
            refetch(u.messageId)
        case .updateMessageEdited(let u) where u.chatId == chatId:
            refetch(u.messageId)
        case .updateMessageInteractionInfo(let u) where u.chatId == chatId:
            refetch(u.messageId)
        case .updateMessageIsPinned(let u) where u.chatId == chatId:
            refetch(u.messageId)
        case .updateChatReadOutbox(let u) where u.chatId == chatId:
            // Галочки «прочитано» берутся из ChatStore, просто перерисовываем.
            DispatchQueue.main.async { self.onChange?() }
        default:
            break
        }
    }

    private func replace(id: Int64, with message: Message) {
        if let i = messages.firstIndex(where: { $0.id == id }) {
            messages[i] = message
        } else {
            messages.insert(message, at: 0)
        }
        messages.sort { $0.id > $1.id }
        onChange?()
    }

    /// Модели TDLib неизменяемые — после правки берём сообщение целиком заново.
    private func refetch(_ id: Int64) {
        Task {
            guard let fresh = await service?.message(chatId: chatId, id: id),
                  let i = messages.firstIndex(where: { $0.id == id }) else { return }
            messages[i] = fresh
            onChange?()
        }
    }
}
