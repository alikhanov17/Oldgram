import Foundation
import TDLibKit

/// Текст последнего сообщения для списка чатов — подписи как в русской локализации Telegram.
enum MessagePreview {
    static func text(_ message: Message?) -> String {
        guard let message else { return "" }
        switch message.content {
        case .messageText(let t):
            return fold(t.text.text)
        case .messagePhoto(let p):
            return withCaption("Фотография", p.caption.text)
        case .messageVideo(let v):
            return withCaption("Видео", v.caption.text)
        case .messageAnimation(let a):
            return withCaption("GIF", a.caption.text)
        case .messageVoiceNote(let v):
            return withCaption("Голосовое сообщение", v.caption.text)
        case .messageVideoNote:
            return "Видеосообщение"
        case .messageDocument(let d):
            let name = d.document.fileName.isEmpty ? "Файл" : d.document.fileName
            return withCaption(name, d.caption.text)
        case .messageAudio(let a):
            let parts = [a.audio.performer, a.audio.title].filter { !$0.isEmpty }
            return parts.isEmpty ? "Музыка" : parts.joined(separator: " — ")
        case .messageSticker(let s):
            return s.sticker.emoji.isEmpty ? "Стикер" : "\(s.sticker.emoji) Стикер"
        case .messageAnimatedEmoji(let e):
            return e.emoji
        case .messageLocation, .messageVenue:
            return "Геопозиция"
        case .messageLiveLocation:
            return "Трансляция геопозиции"
        case .messageContact:
            return "Контакт"
        case .messagePoll(let p):
            return "📊 " + p.poll.question.text
        case .messageCall:
            return message.isOutgoing ? "Исходящий звонок" : "Входящий звонок"
        case .messageDice(let d):
            return d.emoji
        case .messageExpiredPhoto:
            return "Фотография истекла"
        case .messageExpiredVideo:
            return "Видео истекло"
        case .messageChatAddMembers, .messageChatJoinByLink, .messageChatJoinByRequest:
            return "Вступил(а) в группу"
        case .messageChatDeleteMember:
            return "Покинул(а) группу"
        case .messageChatChangeTitle(let t):
            return "Название изменено на «\(t.title)»"
        case .messageChatChangePhoto:
            return "Фото группы обновлено"
        case .messagePinMessage:
            return "Сообщение закреплено"
        case .messageBasicGroupChatCreate, .messageSupergroupChatCreate:
            return "Группа создана"
        case .messageContactRegistered:
            return "Теперь в Telegram"
        default:
            return "Сообщение"
        }
    }

    /// Служебные сообщения в группах идут без строки автора.
    static func isService(_ message: Message) -> Bool {
        switch message.content {
        case .messageChatAddMembers, .messageChatJoinByLink, .messageChatJoinByRequest, .messageChatDeleteMember,
             .messageChatChangeTitle, .messageChatChangePhoto, .messagePinMessage, .messageBasicGroupChatCreate,
             .messageSupergroupChatCreate, .messageContactRegistered:
            return true
        default:
            return false
        }
    }

    private static func withCaption(_ kind: String, _ caption: String) -> String {
        caption.isEmpty ? kind : fold(caption)
    }

    /// foldLineBreaks: переводы строк в пробелы, чтобы превью не рвалось.
    private static func fold(_ s: String) -> String {
        s.split(whereSeparator: \.isNewline).joined(separator: " ")
    }
}

/// stringForRelativeTimestamp: сегодня — время, за последнюю неделю — день недели, дальше — дата.
enum ChatDateFormat {
    private static let time: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let date: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "dd.MM.yy"
        return f
    }()

    private static let weekdays = ["вс", "пн", "вт", "ср", "чт", "пт", "сб"]

    static func listString(_ d: Foundation.Date, now: Foundation.Date = Foundation.Date()) -> String {
        let cal = Calendar.current
        if cal.isDate(d, inSameDayAs: now) { return time.string(from: d) }
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: now)).day ?? 99
        if days < 7, days >= 0 {
            return weekdays[cal.component(.weekday, from: d) - 1]
        }
        return date.string(from: d)
    }
}
