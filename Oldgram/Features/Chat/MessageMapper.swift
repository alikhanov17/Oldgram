import Foundation
import TDLibKit

/// TDLib → MessageModel / RichText.
@MainActor
enum MessageMapper {
    static func rich(_ f: FormattedText?) -> RichText? {
        guard let f, !f.text.isEmpty else { return nil }
        let ns = f.text as NSString
        let entities: [RichText.Entity] = f.entities.compactMap { e in
            let range = NSRange(location: e.offset, length: e.length)
            let kind: RichText.Kind?
            switch e.type {
            case .textEntityTypeBold: kind = .bold
            case .textEntityTypeItalic: kind = .italic
            case .textEntityTypeUnderline: kind = .underline
            case .textEntityTypeStrikethrough: kind = .strike
            case .textEntityTypeCode: kind = .code
            case .textEntityTypePre, .textEntityTypePreCode: kind = .pre
            case .textEntityTypeSpoiler: kind = .spoiler
            case .textEntityTypeBlockQuote, .textEntityTypeExpandableBlockQuote: kind = .quote
            case .textEntityTypeUrl:
                kind = range.location + range.length <= ns.length ? .url(ns.substring(with: range)) : nil
            case .textEntityTypeTextUrl(let t): kind = .url(t.url)
            case .textEntityTypeMention:
                kind = range.location + range.length <= ns.length ? .mention(ns.substring(with: range)) : nil
            case .textEntityTypeMentionName(let m): kind = .mentionName(m.userId)
            case .textEntityTypeHashtag, .textEntityTypeCashtag, .textEntityTypeBotCommand: kind = .hashtag
            case .textEntityTypeEmailAddress: kind = .email
            case .textEntityTypePhoneNumber: kind = .phone
            case .textEntityTypeCustomEmoji(let c): kind = .customEmoji(c.customEmojiId.rawValue)
            default: kind = nil
            }
            return kind.map { RichText.Entity(kind: $0, range: range) }
        }
        return RichText(text: f.text, entities: entities)
    }

    static func plainText(_ s: String) -> RichText { RichText(text: s, entities: []) }

    /// Самый подходящий размер фото для пузыря: не меньше ~ 2× ширины показа.
    static func bestSize(_ sizes: [PhotoSize], target: Int = 640) -> PhotoSize? {
        let sorted = sizes.sorted { $0.width * $0.height < $1.width * $1.height }
        return sorted.first { max($0.width, $0.height) >= target } ?? sorted.last
    }

    /// Содержимое сообщения: медиа и подпись/текст.
    static func content(_ m: Message) -> (RichText?, MessageModel.Media?) {
        switch m.content {
        case .messageText(let t):
            return (rich(t.text), nil)
        case .messagePhoto(let p):
            guard let best = bestSize(p.photo.sizes), let largest = bestSize(p.photo.sizes, target: 4000) else {
                return (rich(p.caption), .placeholder("Фотография"))
            }
            let item = MessageModel.MediaItem(
                messageId: m.id, thumb: FileRef(best.photo), mini: p.photo.minithumbnail?.data,
                full: FileRef(largest.photo), width: best.width, height: best.height,
                isVideo: false, duration: 0, hasSpoiler: p.hasSpoiler
            )
            return (rich(p.caption), .photo(item))
        case .messageVideo(let v):
            let item = MessageModel.MediaItem(
                messageId: m.id, thumb: v.video.thumbnail.flatMap { $0.format == .thumbnailFormatJpeg ? FileRef($0.file) : nil },
                mini: v.video.minithumbnail?.data, full: FileRef(v.video.video),
                width: v.video.width, height: v.video.height, isVideo: true, duration: v.video.duration, hasSpoiler: v.hasSpoiler
            )
            return (rich(v.caption), .video(item))
        case .messageAnimation(let a):
            let item = MessageModel.MediaItem(
                messageId: m.id, thumb: a.animation.thumbnail.flatMap { $0.format == .thumbnailFormatJpeg ? FileRef($0.file) : nil },
                mini: a.animation.minithumbnail?.data, full: FileRef(a.animation.animation),
                width: a.animation.width, height: a.animation.height, isVideo: true, duration: a.animation.duration, hasSpoiler: a.hasSpoiler
            )
            return (rich(a.caption), .gif(item))
        case .messageVideoNote(let v):
            let item = MessageModel.MediaItem(
                messageId: m.id, thumb: v.videoNote.thumbnail.map { FileRef($0.file) }, mini: v.videoNote.minithumbnail?.data,
                full: FileRef(v.videoNote.video), width: v.videoNote.length, height: v.videoNote.length,
                isVideo: true, duration: v.videoNote.duration, hasSpoiler: false
            )
            return (nil, .videoNote(item))
        case .messageSticker(let s):
            return (nil, .sticker(sticker(s.sticker)))
        case .messageAnimatedEmoji(let e):
            if let s = e.animatedEmoji.sticker { return (nil, .sticker(sticker(s))) }
            return (plainText(e.emoji), nil)
        case .messageDocument(let d):
            let ext = (d.document.fileName as NSString).pathExtension.uppercased()
            let item = MessageModel.FileItem(
                file: FileRef(d.document.document),
                name: d.document.fileName.isEmpty ? "Файл" : d.document.fileName,
                subtitle: MessageModel.sizeText(d.document.document.size) + (ext.isEmpty ? "" : " " + ext),
                thumb: d.document.thumbnail.map { FileRef($0.file) }, isMusic: false, duration: 0
            )
            return (rich(d.caption), .file(item))
        case .messageAudio(let a):
            let title = a.audio.title.isEmpty ? (a.audio.fileName.isEmpty ? "Аудио" : a.audio.fileName) : a.audio.title
            let item = MessageModel.FileItem(
                file: FileRef(a.audio.audio), name: title,
                subtitle: a.audio.performer.isEmpty ? MessageModel.durationText(a.audio.duration) : a.audio.performer,
                thumb: a.audio.albumCoverThumbnail.map { FileRef($0.file) }, isMusic: true, duration: a.audio.duration
            )
            return (rich(a.caption), .file(item))
        case .messageVoiceNote(let v):
            let item = MessageModel.VoiceItem(
                file: FileRef(v.voiceNote.voice), duration: v.voiceNote.duration,
                waveform: MessageModel.decodeWaveform(v.voiceNote.waveform),
                isOgg: v.voiceNote.mimeType.contains("ogg") || v.voiceNote.mimeType.isEmpty, isListened: v.isListened
            )
            return (rich(v.caption), .voice(item))
        default:
            return (nil, .placeholder(MessagePreview.text(m)))
        }
    }

    static func sticker(_ s: Sticker) -> MessageModel.StickerItem {
        let format: MessageModel.StickerFormat = switch s.format {
        case .stickerFormatWebp: .webp
        case .stickerFormatTgs: .tgs
        case .stickerFormatWebm: .webm
        }
        return MessageModel.StickerItem(
            file: FileRef(s.sticker), thumb: s.thumbnail.map { FileRef($0.file) },
            thumbIsTgs: s.thumbnail?.format == .thumbnailFormatTgs,
            format: format, width: s.width, height: s.height
        )
    }

    /// «Переслано от …».
    static func forwardName(_ m: Message, store: ChatStore) -> String? {
        guard let f = m.forwardInfo else { return nil }
        switch f.origin {
        case .messageOriginUser(let u):
            guard let user = store.users[u.senderUserId] else { return "Неизвестный" }
            return [user.firstName, user.lastName].filter { !$0.isEmpty }.joined(separator: " ")
        case .messageOriginHiddenUser(let h): return h.senderName
        case .messageOriginChat(let c): return store.chats[c.senderChatId]?.title ?? c.authorSignature
        case .messageOriginChannel(let c): return store.chats[c.chatId]?.title ?? c.authorSignature
        }
    }
}
